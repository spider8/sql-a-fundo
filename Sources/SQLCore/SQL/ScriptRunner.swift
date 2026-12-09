import Foundation

/// Um comando executado: o que voltou ou o erro, e quanto demorou.
public struct StatementRun: Hashable, Sendable, Identifiable {
    public let index: Int
    public let sql: String
    /// Onde o comando começa no script (UTF-16).
    public let start: Int
    public let words: String
    public var result: PGResult?
    /// Total de linhas, antes do corte para exibição.
    public var total: Int = 0
    public var error: PGError?
    public var ms: Double = 0

    public var id: Int { index }

    /// "SELECT 3", "UPDATE 1"…
    public var command: String { result?.command ?? "" }
}

public enum RunMode: String, Sendable, Codable {
    /// Dentro de BEGIN … ROLLBACK: nada fica gravado.
    case rollback
    /// Dentro de BEGIN … COMMIT.
    case commit
    /// Como veio: o script controla a transação (ou tem comandos que não rodam numa).
    case raw
}

/// Um script inteiro executado comando a comando.
public struct ScriptRun: Hashable, Sendable {
    public var statements: [StatementRun] = []
    public var error: PGError?
    /// Comando que falhou, com a posição dele no script.
    public var errorStatement: StatementRun?
    public var mode: RunMode = .rollback
    public var notices: [String] = []
    public var ms: Double = 0
    /// Quantos BEGIN/COMMIT/ROLLBACK foram ignorados.
    public var droppedTx = 0
    /// Plano (EXPLAIN ANALYZE, FORMAT JSON) da última consulta, quando pedido.
    public var plan: Plan?
    public var planSQL: String?
    public var planError: String?
    /// Falha na preparação do cenário, que não é culpa do código do usuário.
    public var internalError: String?

    public init() {}

    /// O último resultado com colunas: é ele que os exercícios comparam.
    public var last: PGResult? { statements.last { $0.result?.hasRows == true }?.result }
}

func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

public enum ScriptRunner {
    public static let displayLimit = 500

    /// Roda um script dentro de BEGIN … ROLLBACK (ou COMMIT), comando a comando. Se o script
    /// controla a própria transação ou tem comandos que não rodam numa (VACUUM, CREATE INDEX
    /// CONCURRENTLY), roda como veio.
    public static func run(_ c: PGConnection, _ sql: String, searchPath: String = "public", mode: RunMode = .rollback,
                           limit: Int = displayLimit, continueOnError: Bool = false, timeoutMs: Int? = nil) throws -> ScriptRun {
        let stmts = SQLText.split(sql)
        var res = ScriptRun()
        guard !stmts.isEmpty else { return res }
        let t0 = nowMs()
        var mode = mode
        let controls = stmts.contains { SQLText.isTxControl($0.text) }
        if mode != .raw, controls || stmts.contains(where: { SQLText.needsNoTx($0.text) }) { mode = .raw }
        res.mode = mode
        defer {
            if mode == .commit, res.error == nil { _ = try? c.execNow("COMMIT") }
            else if mode != .raw || controls { _ = try? c.execNow("ROLLBACK") }
            if timeoutMs != nil { _ = try? c.execNow("SET statement_timeout = 0") }
        }
        try c.execNow("SET search_path TO \(searchPath)")
        if let timeoutMs { try c.execNow("SET statement_timeout = \(timeoutMs)") }
        if mode != .raw { try c.execNow("BEGIN") }
        for (k, s) in stmts.enumerated() {
            var entry = StatementRun(index: k, sql: s.text, start: s.start, words: SQLText.leadingWords(s.text))
            let e0 = nowMs()
            do {
                let (r, notices) = try c.execNow(s.text)
                res.notices += notices
                entry.total = r.rows.count
                var shown = r
                if r.rows.count > limit { shown.rows = Array(r.rows.prefix(limit)) }
                entry.result = shown
            } catch let e as PGError {
                entry.error = e
                if res.error == nil { res.error = e; res.errorStatement = entry }
            }
            entry.ms = nowMs() - e0
            res.statements.append(entry)
            if entry.error != nil, !continueOnError { break }
        }
        res.ms = nowMs() - t0
        return res
    }

    /// Roda um script sem gravar nada e, se ele terminar numa consulta, mede o plano dela com
    /// EXPLAIN ANALYZE. É o "Experimentar" dos exercícios e o editor de consultas.
    public static func tryRun(_ c: PGConnection, _ sql: String, searchPath: String = "public", prep: String = "", setup: String = "",
                              explain: Bool = true, analyzeOptions: String = "ANALYZE, BUFFERS", limit: Int = displayLimit,
                              timeoutMs: Int? = nil) throws -> ScriptRun {
        let all = SQLText.split(sql)
        let stmts = all.filter { !SQLText.isTxControl($0.text) }
        var res = ScriptRun()
        res.droppedTx = all.count - stmts.count
        guard !stmts.isEmpty else { return res }
        let t0 = nowMs()
        try c.execNow("BEGIN")
        defer {
            _ = try? c.execNow("ROLLBACK")
            _ = try? c.execNow("DEALLOCATE ALL")
        }
        try c.execNow("SET LOCAL search_path TO \(searchPath)")
        if let timeoutMs { try c.execNow("SET LOCAL statement_timeout = \(timeoutMs)") }
        do {
            if !prep.isEmpty { try execScript(c, prep) }
            if !setup.isEmpty { try execScript(c, setup) }
        } catch let e as PGError {
            res.internalError = "A preparação do cenário falhou: \(e.message)"
            return res
        }
        var lastQuery: String?
        for (k, s) in stmts.enumerated() {
            var entry = StatementRun(index: k, sql: s.text, start: s.start, words: SQLText.leadingWords(s.text))
            let e0 = nowMs()
            do {
                let (r, notices) = try c.execNow(s.text)
                res.notices += notices
                entry.total = r.rows.count
                var shown = r
                if r.rows.count > limit { shown.rows = Array(r.rows.prefix(limit)) }
                entry.result = shown
                if r.hasRows, SQLText.isQueryish(s.text) { lastQuery = s.text } else if !r.hasRows { lastQuery = nil }
            } catch let e as PGError {
                entry.error = e
                if res.error == nil { res.error = e; res.errorStatement = entry }
            }
            entry.ms = nowMs() - e0
            res.statements.append(entry)
            if entry.error != nil { lastQuery = nil; break }
        }
        if explain, let q = lastQuery, SQLText.isExplainable(q) {
            do {
                try c.execNow("SAVEPOINT plano")
                let r = try c.execNow("EXPLAIN (\(analyzeOptions), FORMAT JSON) " + trimSemicolon(q)).result
                res.plan = r.rows.first?.first.flatMap { $0 }.flatMap(Plan.init(json:))
                res.planSQL = q
                try c.execNow("ROLLBACK TO SAVEPOINT plano")
            } catch let e as PGError {
                res.planError = e.message
            }
        }
        res.ms = nowMs() - t0
        return res
    }

    /// Roda cada comando de um script de preparação; o primeiro erro interrompe.
    public static func execScript(_ c: PGConnection, _ sql: String) throws {
        for s in SQLText.split(sql) { try c.execNow(s.text) }
    }

    static func trimSemicolon(_ s: String) -> String {
        s.replacingOccurrences(of: #";\s*$"#, with: "", options: .regularExpression)
    }
}
