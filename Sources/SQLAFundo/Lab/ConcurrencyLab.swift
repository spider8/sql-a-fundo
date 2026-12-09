import Foundation
import Observation
import SQLCore

/// O laboratório de concorrência ao vivo: duas sessões de verdade no banco loja (A e B), cada
/// uma na sua conexão, e um observador que lê `pg_stat_activity`, `pg_locks` e as páginas da
/// tabela sem participar das transações. Um comando bloqueado simplesmente não volta até o
/// lock ser liberado; enquanto isso a outra sessão continua livre.
@MainActor
@Observable
final class ConcurrencyLab {
    enum Side: String, CaseIterable, Hashable, Sendable {
        case a = "A", b = "B"

        var other: Side { self == .a ? .b : .a }
    }

    enum Mode: String, CaseIterable, Hashable {
        case scenario = "Roteiros"
        case free = "Livre"
    }

    enum Isolation: String, CaseIterable, Hashable, Sendable {
        case readCommitted = "READ COMMITTED"
        case repeatableRead = "REPEATABLE READ"
        case serializable = "SERIALIZABLE"

        static func parse(_ sql: String) -> Isolation? {
            let s = sql.uppercased()
            if s.contains("SERIALIZABLE") { return .serializable }
            if s.contains("REPEATABLE READ") { return .repeatableRead }
            if s.contains("READ COMMITTED") || s.contains("READ UNCOMMITTED") { return .readCommitted }
            return nil
        }
    }

    struct Entry: Identifiable {
        enum State {
            case pending
            case running
            case waiting(blockers: [Int32])
            case done(PGResult)
            case failed(PGError)
        }

        let id: Int
        let side: Side
        var sql: String
        var note: String?
        var state: State = .pending
        /// Esperou por um lock antes de terminar ("desbloqueada · UPDATE 1").
        var waited = false

        var isWaiting: Bool { if case .waiting = state { true } else { false } }
        var isPending: Bool { if case .pending = state { true } else { false } }
    }

    /// Uma versão física (tupla) da linha observada.
    struct Version: Identifiable, Hashable {
        let ctid: String
        let xmin: String
        let xmax: String
        let rowID: String
        let value: String?
        /// committed, in progress, aborted (de `txid_status`).
        let xminStatus: String?
        /// none, update, lock, multi, invalid, unknown.
        let xmaxKind: String
        let xmaxStatus: String?
        var seenBy: Set<Side> = []

        var id: String { ctid }
    }

    /// O que a sessão fez desde o último BEGIN, para saber se uma leitura extra (a sonda das
    /// versões) mudaria o comportamento dela.
    private struct TxTrack {
        var open = false
        var isolation: Isolation = .readCommitted
        var snapshot = false
    }

    var mode: Mode = .scenario {
        didSet { if mode != oldValue { reset() } }
    }
    var scenario: ConcurrencyScenario = ConcurrencyScenario.all[0] {
        didSet { if scenario != oldValue { reset() } }
    }
    var isolation: Isolation = .readCommitted {
        didSet { if isolation != oldValue, mode == .scenario { reset() } }
    }
    var freeSQL: [Side: String] = [
        .a: "UPDATE produtos SET estoque = estoque - 1\nWHERE id = 1;",
        .b: "SELECT id, estoque FROM produtos\nWHERE id = 1;",
    ]
    /// Produto observado no modo livre.
    var freeRowID = 1 {
        didSet { if freeRowID != oldValue { Task { await refresh() } } }
    }

    private(set) var entries: [Entry] = ConcurrencyScenario.all[0].entries(.readCommitted)
    /// Quantos passos já começaram.
    private(set) var cursor = 0
    private(set) var playing = false
    /// Passo em andamento em cada sessão.
    private(set) var running: [Side: Int] = [:]
    private(set) var pids: [Side: Int32] = [:]
    /// Os xids que cada sessão recebeu, do mais antigo ao atual.
    private(set) var xids: [Side: [String]] = [:]
    /// `pg_stat_activity.state` de cada sessão.
    private(set) var states: [Side: String] = [:]
    private(set) var waitingLocks = 0
    private(set) var versions: [Version] = []
    private(set) var usesPageInspect = true
    private(set) var problem: String?
    /// Texto curto quando o roteiro terminou e os valores originais voltaram para a tabela.
    private(set) var restoredNote: String?

    @ObservationIgnored private var db: DatabaseService?
    @ObservationIgnored private var sessions: [Side: PGConnection] = [:]
    @ObservationIgnored private var observer: PGConnection?
    @ObservationIgnored private var preparing: Task<Void, Error>?
    @ObservationIgnored private var resetting: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var playTask: Task<Void, Never>?
    @ObservationIgnored private var playToken: UUID?
    /// Os valores da linha observada antes do roteiro, com a linha a que se referem.
    @ObservationIgnored private var originals: (watch: ConcurrencyWatch, values: [(id: Int, value: String?)])?
    @ObservationIgnored private var tx: [Side: TxTrack] = [:]
    @ObservationIgnored private var lastRead: [Side: String] = [:]
    /// Sobe a cada recomeço: respostas de comandos antigos são descartadas.
    @ObservationIgnored private var epoch = 0

    func bind(_ db: DatabaseService) {
        self.db = db
    }

    var watch: ConcurrencyWatch {
        mode == .scenario ? scenario.watch : ConcurrencyWatch(table: "produtos", ids: [freeRowID], column: "estoque")
    }

    var isFinished: Bool { mode == .scenario && cursor == entries.count && running.isEmpty }

    /// Um passo acabou de começar e ainda não terminou nem foi visto esperando um lock: o
    /// próximo só sai depois disso, senão a ordem dos acontecimentos fica por conta da sorte.
    private var settling: Bool {
        running.values.contains { i in
            if case .running = entries[i].state { true } else { false }
        }
    }

    var canStep: Bool {
        mode == .scenario && cursor < entries.count && !settling && running[entries[cursor].side] == nil
    }

    func isBusy(_ side: Side) -> Bool { running[side] != nil }

    func side(ofPID pid: Int32) -> Side? { pids.first { $0.value == pid }?.key }

    func currentXID(_ side: Side) -> String? { xids[side]?.last }

    /// Qual sessão recebeu este xid, para as versões da linha dizerem "criada por A".
    func owner(ofXID xid: String) -> Side? {
        Side.allCases.first { xids[$0]?.contains(xid) == true }
    }

    func step() {
        guard canStep else { return }
        let i = cursor
        cursor += 1
        start(i)
    }

    func togglePlay() {
        if playing {
            stopPlaying()
            return
        }
        guard mode == .scenario, cursor < entries.count else { return }
        playing = true
        let token = UUID()
        playToken = token
        playTask = Task {
            while self.playToken == token, self.cursor < self.entries.count {
                if self.canStep {
                    self.step()
                    try? await Task.sleep(for: .milliseconds(900))
                } else {
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
            if self.playToken == token { self.stopPlaying() }
        }
    }

    private func stopPlaying() {
        playing = false
        playToken = nil
        playTask?.cancel()
        playTask = nil
    }

    /// Modo livre: roda o texto do editor (ou um BEGIN/COMMIT/ROLLBACK) na sessão.
    func run(_ side: Side, _ sql: String) {
        let text = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode == .free, !text.isEmpty, running[side] == nil else { return }
        entries.append(Entry(id: entries.count, side: side, sql: text, note: nil))
        cursor = entries.count
        start(entries.count - 1)
    }

    func begin(_ side: Side) {
        run(side, "BEGIN ISOLATION LEVEL \(isolation.rawValue);")
    }

    /// Desfaz as duas transações, devolve os valores originais da linha observada e fecha as
    /// conexões. O próximo passo abre conexões novas.
    func reset(restore: Bool = true) {
        epoch += 1
        stopPlaying()
        pollTask?.cancel()
        pollTask = nil
        let connections = Array(sessions.values)
        let observer = self.observer
        let originals = restore ? self.originals : nil
        sessions = [:]
        self.observer = nil
        self.originals = nil
        preparing = nil
        running = [:]
        pids = [:]
        xids = [:]
        states = [:]
        tx = [:]
        lastRead = [:]
        cursor = 0
        waitingLocks = 0
        versions = []
        problem = nil
        restoredNote = nil
        entries = mode == .scenario ? scenario.entries(isolation) : []
        let previous = resetting
        resetting = Task {
            await previous?.value
            for c in connections { c.cancel() }
            // Juntos: se B espera um lock de A, o ROLLBACK de B só volta depois do de A.
            await withTaskGroup(of: Void.self) { group in
                for c in connections {
                    group.addTask { _ = try? await c.perform { try $0.execNow("ROLLBACK") } }
                }
            }
            if let originals, let observer {
                let sql = Self.restoreSQL(originals.watch, originals.values)
                _ = try? await observer.perform { try $0.execNow(sql) }
            }
        }
    }

    /// Na saída do app: desfaz as transações, devolve os valores e espera tudo terminar.
    func finish() async {
        reset()
        await resetting?.value
    }

    /// `pg_locks` das duas sessões, para o popover.
    func fetchLocks() async -> Result<PGResult, PGError>? {
        guard let observer, let a = pids[.a], let b = pids[.b] else { return nil }
        let sql = """
            SELECT CASE l.pid WHEN \(a) THEN 'A' ELSE 'B' END AS sessão, l.locktype, l.relation::regclass AS relação,
                   l.page, l.tuple, l.virtualxid, l.transactionid, l.mode, l.granted
            FROM pg_locks l
            WHERE l.pid IN (\(a), \(b))
            ORDER BY 1, l.granted DESC, l.locktype
            """
        do {
            return .success(try await observer.perform { try $0.execNow(sql).result })
        } catch {
            return .failure(Self.pgError(error))
        }
    }

    private func start(_ i: Int) {
        let side = entries[i].side
        running[side] = i
        entries[i].state = .running
        problem = nil
        let epoch = epoch
        Task {
            do {
                try await prepare()
            } catch {
                guard epoch == self.epoch else { return }
                self.finish(i, side, .failure(Self.pgError(error)))
                self.problem = Self.pgError(error).message
                return
            }
            guard epoch == self.epoch, let connection = self.sessions[side] else { return }
            let sql = self.entries[i].sql.replacingOccurrences(of: ":lido", with: self.lastRead[side] ?? "NULL")
            self.entries[i].sql = sql
            self.startPolling()
            let outcome: Result<PGResult, PGError>
            do {
                outcome = .success(try await connection.perform { try $0.execNow(sql).result })
            } catch {
                outcome = .failure(Self.pgError(error))
            }
            guard epoch == self.epoch else { return }
            self.finish(i, side, outcome)
            await self.refresh()
            await self.restoreIfFinished()
        }
    }

    private func finish(_ i: Int, _ side: Side, _ outcome: Result<PGResult, PGError>) {
        running[side] = nil
        switch outcome {
        case .success(let result):
            entries[i].state = .done(result)
            if result.hasRows, let first = result.rows.first?.first, let value = first {
                lastRead[side] = value
            }
            track(side, entries[i].sql)
        case .failure(let error):
            entries[i].state = .failed(error)
            if error.code == "08001" || error.code == "08006" {
                problem = "A conexão com o PostgreSQL caiu. Recomece o laboratório."
            }
        }
    }

    private func track(_ side: Side, _ sql: String) {
        var t = tx[side] ?? TxTrack()
        for statement in SQLText.split(sql).map(\.text) {
            let words = SQLText.leadingWords(statement, count: 2)
            if words.hasPrefix("BEGIN") || words.hasPrefix("START") {
                t = TxTrack(open: true, isolation: Isolation.parse(statement) ?? .readCommitted)
            } else if SQLText.isTxControl(statement) {
                t = TxTrack()
            } else if words == "SET TRANSACTION" {
                t.isolation = Isolation.parse(statement) ?? t.isolation
            } else if t.open {
                t.snapshot = true
            }
        }
        tx[side] = t
    }

    /// Ler a linha de dentro da sessão só é inofensivo fora de transação, em READ COMMITTED ou
    /// em REPEATABLE READ depois da foto tirada. Em SERIALIZABLE a leitura criaria dependências.
    private func canProbe(_ side: Side) -> Bool {
        let t = tx[side] ?? TxTrack()
        guard t.open else { return true }
        switch t.isolation {
        case .readCommitted: return true
        case .repeatableRead: return t.snapshot
        case .serializable: return false
        }
    }

    private var connected: Bool {
        observer?.isAlive == true && Side.allCases.allSatisfy { sessions[$0]?.isAlive == true }
    }

    private func prepare() async throws {
        if let resetting { await resetting.value }
        if let preparing { return try await preparing.value }
        guard !connected else { return }
        let task = Task { try await self.openConnections() }
        preparing = task
        defer { preparing = nil }
        try await task.value
    }

    private func openConnections() async throws {
        guard let db, db.isReady else { throw PGError(message: "O PostgreSQL ainda não está pronto.") }
        let epoch = epoch
        var opened: [Side: PGConnection] = [:]
        for side in Side.allCases {
            if let c = sessions[side], c.isAlive {
                opened[side] = c
            } else {
                opened[side] = try await db.openSession("sessão \(side.rawValue)")
            }
        }
        let observer: PGConnection
        if let current = self.observer, current.isAlive {
            observer = current
        } else {
            observer = try await db.openSession("observador")
        }
        let watch = watch
        let capture = mode == .scenario && originals == nil
        let (pageinspect, values) = try await observer.perform { c -> (Bool, [(id: Int, value: String?)]) in
            // O observador nunca deve ficar preso atrás de um lock das sessões.
            try c.execNow("SET lock_timeout = '3s'")
            let ext = try c.execNow("SELECT 1 FROM pg_extension WHERE extname = 'pageinspect'").result.rows.count == 1
            guard capture else { return (ext, []) }
            let ids = watch.ids.map(String.init).joined(separator: ", ")
            let rows = try c.execNow("SELECT id, \(watch.column)::text FROM \(watch.table) WHERE id IN (\(ids))").result.rows
            return (ext, rows.compactMap { row in row[0].flatMap(Int.init).map { (id: $0, value: row[1]) } })
        }
        guard epoch == self.epoch else { throw CancellationError() }
        sessions = opened
        self.observer = observer
        pids = opened.mapValues(\.backendPID)
        usesPageInspect = pageinspect
        if capture { originals = (watch, values) }
    }

    private func startPolling() {
        guard pollTask == nil else { return }
        let epoch = epoch
        pollTask = Task {
            while self.epoch == epoch, !self.running.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
                await self.pollActivity()
            }
            if self.epoch == epoch { self.pollTask = nil }
        }
    }

    /// Lê o estado das duas sessões no observador e marca quem está esperando um lock.
    private func pollActivity() async {
        guard let observer, let a = pids[.a], let b = pids[.b] else { return }
        let epoch = epoch
        let sql = """
            SELECT pid, backend_xid::text, state, wait_event_type, pg_blocking_pids(pid)::text,
                   (SELECT count(*) FROM pg_locks l WHERE l.pid IN (\(a), \(b)) AND NOT l.granted)
            FROM pg_stat_activity
            WHERE pid IN (\(a), \(b))
            """
        guard let rows = try? await observer.perform({ try $0.execNow(sql).result.rows }), epoch == self.epoch else { return }
        var waiting = 0
        for row in rows {
            guard let pid = row[0].flatMap({ Int32($0) }), let side = side(ofPID: pid) else { continue }
            if let xid = row[1], xids[side]?.last != xid { xids[side, default: []].append(xid) }
            states[side] = row[2]
            waiting = row[5].flatMap { Int($0) } ?? 0
            guard let i = running[side] else { continue }
            let blockers = (row[4] ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                .split(separator: ",").compactMap { Int32($0) }
            if row[3] == "Lock" {
                entries[i].state = .waiting(blockers: blockers)
                entries[i].waited = true
            }
        }
        waitingLocks = waiting
    }

    private func refresh() async {
        guard let observer else { return }
        await pollActivity()
        let epoch = epoch
        let watch = watch
        let pageinspect = usesPageInspect
        let sql = pageinspect ? Self.pageSQL(watch) : Self.visibleSQL(watch)
        let physical = try? await observer.perform { try Self.versions($0.execNow(sql).result) }
        var seen: [Side: [Version]] = [:]
        for side in Side.allCases where running[side] == nil && canProbe(side) {
            guard let c = sessions[side] else { continue }
            let probe = Self.visibleSQL(watch)
            seen[side] = try? await c.perform { try Self.versions($0.execNow(probe).result) }
        }
        guard epoch == self.epoch, var rows = physical else { return }
        if !pageinspect {
            for version in seen.values.joined() where !rows.contains(where: { $0.ctid == version.ctid }) {
                rows.append(version)
            }
        }
        for i in rows.indices {
            for (side, visible) in seen where visible.contains(where: { $0.ctid == rows[i].ctid }) {
                rows[i].seenBy.insert(side)
            }
        }
        versions = rows
    }

    /// O roteiro chegou ao fim com as duas sessões fora de transação: os valores alterados
    /// voltam ao original, e o painel continua mostrando como a linha ficou.
    private func restoreIfFinished() async {
        guard isFinished, let originals, let observer,
              Side.allCases.allSatisfy({ (states[$0] ?? "idle") == "idle" }) else { return }
        let epoch = epoch
        let sql = Self.restoreSQL(originals.watch, originals.values)
        guard (try? await observer.perform({ try $0.execNow(sql) })) != nil, epoch == self.epoch else { return }
        self.originals = nil
        let values = originals.values.map { $0.value ?? "NULL" }.joined(separator: ", ")
        restoredNote = "O roteiro terminou e \(originals.watch.column) voltou ao valor original (\(values)): o banco loja fica como estava."
    }

    private static func restoreSQL(_ watch: ConcurrencyWatch, _ originals: [(id: Int, value: String?)]) -> String {
        originals.map { row in
            let literal = row.value.map { "'" + $0.replacingOccurrences(of: "'", with: "''") + "'" } ?? "NULL"
            return "UPDATE \(watch.table) SET \(watch.column) = \(literal) WHERE id = \(row.id) AND \(watch.column) IS DISTINCT FROM \(literal)"
        }
        .joined(separator: ";\n")
    }

    /// As tuplas da linha direto da página, com pageinspect: inclusive as que nenhuma sessão vê.
    private static func pageSQL(_ watch: ConcurrencyWatch) -> String {
        let ids = watch.ids.map(String.init).joined(separator: ", ")
        let attnum = "(SELECT attnum FROM pg_attribute WHERE attrelid = '\(watch.table)'::regclass AND attname = '\(watch.column)')"
        return """
            WITH t AS (
              SELECT b.blk, h.lp, h.t_xmin, h.t_xmax, h.t_infomask,
                     tuple_data_split('\(watch.table)'::regclass, h.t_data, h.t_infomask, h.t_infomask2, h.t_bits) AS a
              FROM generate_series(0, (pg_relation_size('\(watch.table)') / current_setting('block_size')::int)::int - 1) AS b(blk),
                   heap_page_items(get_raw_page('\(watch.table)', b.blk)) AS h
              WHERE h.lp_flags = 1 AND h.t_data IS NOT NULL
            ), d AS (
              SELECT t.*, \(int4("a[1]")) AS id, a[\(attnum)] AS v FROM t
            )
            SELECT format('(%s,%s)', blk, lp), t_xmin::text, t_xmax::text, id::text, \(decode("v", watch.kind)),
                   CASE WHEN t_infomask & 768 = 768 THEN 'committed' ELSE txid_status(t_xmin::text::bigint) END,
                   CASE WHEN t_xmax::text = '0' THEN 'none'
                        WHEN t_infomask & 4096 <> 0 THEN 'multi'
                        WHEN t_infomask & 128 <> 0 THEN 'lock'
                        WHEN t_infomask & 2048 <> 0 THEN 'invalid'
                        ELSE 'update' END,
                   CASE WHEN t_xmax::text = '0' OR t_infomask & 6144 <> 0 THEN NULL
                        ELSE txid_status(t_xmax::text::bigint) END
            FROM d
            WHERE id IN (\(ids))
            ORDER BY blk, lp
            """
    }

    /// A linha como uma sessão a enxerga (a sonda), no mesmo formato de `pageSQL`.
    private static func visibleSQL(_ watch: ConcurrencyWatch) -> String {
        let ids = watch.ids.map(String.init).joined(separator: ", ")
        return """
            SELECT ctid::text, xmin::text, xmax::text, id::text, \(watch.column)::text,
                   txid_status(xmin::text::bigint), CASE WHEN xmax::text = '0' THEN 'none' ELSE 'unknown' END, NULL
            FROM \(watch.table)
            WHERE id IN (\(ids))
            ORDER BY ctid
            """
    }

    private static func int4(_ bytes: String) -> String {
        "(get_byte(\(bytes), 0) + get_byte(\(bytes), 1) * 256 + get_byte(\(bytes), 2) * 65536 + get_byte(\(bytes), 3)::bigint * 16777216)"
    }

    private static func decode(_ bytes: String, _ kind: ConcurrencyWatch.Kind) -> String {
        switch kind {
        case .integer: int4(bytes) + "::text"
        case .boolean: "(get_byte(\(bytes), 0) = 1)::text"
        }
    }

    nonisolated private static func versions(_ result: PGResult) -> [Version] {
        result.rows.map { r in
            Version(ctid: r[0] ?? "", xmin: r[1] ?? "", xmax: r[2] ?? "0", rowID: r[3] ?? "", value: r[4],
                    xminStatus: r[5], xmaxKind: r[6] ?? "none", xmaxStatus: r[7])
        }
    }

    private static func pgError(_ error: Error) -> PGError {
        if let e = error as? PGError { return e }
        if error is CancellationError { return PGError(message: "Interrompido.") }
        return PGError(message: error.localizedDescription)
    }
}
