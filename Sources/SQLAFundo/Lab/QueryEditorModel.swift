import Foundation
import Observation
import SQLCore

/// Uma execução do editor, para o histórico do painel lateral.
struct QueryHistoryEntry: Identifiable, Hashable {
    let id = UUID()
    let sql: String
    let date: Date
    let ok: Bool
    /// "SELECT 10", "UPDATE 3 · COMMIT", "42P01"…
    let summary: String
    let explained: Bool

    var firstLine: String {
        let lines = sql.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.first { !$0.isEmpty && !$0.hasPrefix("--") } ?? lines.first ?? ""
    }
}

/// Estado do editor de consultas, dividido entre a tela e o painel lateral. O texto fica salvo
/// no progresso (`editor`).
@MainActor
@Observable
final class QueryEditorModel {
    static let defaultText = """
        -- O editor roda no banco loja. ⌘↩ executa; "Explicar" mede o plano da última consulta.
        SELECT p.nome, p.preco, c.nome AS categoria
        FROM produtos p
        JOIN categorias c ON c.id = p.categoria_id
        ORDER BY p.preco DESC
        LIMIT 10;
        """

    enum Output: Hashable { case result, plan }

    static let historyLimit = 15

    var mode: RunMode = .rollback
    var output: Output = .result
    private(set) var run: ScriptRun?
    /// O texto que gerou `run`: a linha do erro só fica marcada enquanto ele não muda.
    private(set) var source: String?
    /// Falha antes de chegar ao banco (PostgreSQL fora do ar, conexão perdida).
    private(set) var failure: String?
    private(set) var running = false
    private(set) var history: [QueryHistoryEntry] = []
    private var runID = 0

    /// Roda o script inteiro, desfeito ao final ou gravado com COMMIT, conforme `mode`.
    func execute(_ sql: String, db: DatabaseService) async {
        let mode = mode
        await perform(sql, db: db, explained: false) { c in
            try ScriptRunner.run(c, sql, mode: mode)
        }
    }

    /// Roda sem gravar nada e mede o plano da última consulta do script.
    func explain(_ sql: String, db: DatabaseService) async {
        await perform(sql, db: db, explained: true) { c in
            try ScriptRunner.tryRun(c, sql, explain: true)
        }
    }

    func clearHistory() {
        history = []
    }

    private func perform(_ sql: String, db: DatabaseService, explained: Bool,
                         _ body: @escaping @Sendable (PGConnection) throws -> ScriptRun) async {
        guard db.isReady, !sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        runID += 1
        let id = runID
        running = true
        defer { if id == runID { running = false } }
        do {
            let result = try await db.run(body)
            guard id == runID else { return }
            run = result
            failure = nil
            output = explained && result.plan != nil ? .plan : .result
            remember(sql, result, explained: explained)
        } catch {
            guard id == runID else { return }
            run = nil
            failure = (error as? PGError)?.message ?? error.localizedDescription
        }
        source = sql
    }

    private func remember(_ sql: String, _ run: ScriptRun, explained: Bool) {
        let summary: String
        if let e = run.error {
            summary = e.code ?? "erro"
        } else {
            let commands = run.statements.map(\.command).filter { !$0.isEmpty }
            var text = commands.count > 2 ? "\(commands.count) comandos" : commands.joined(separator: " · ")
            if run.mode == .commit { text += " · COMMIT" }
            summary = text.isEmpty ? "sem comandos" : text
        }
        history.removeAll { $0.sql == sql }
        history.insert(QueryHistoryEntry(sql: sql, date: .now, ok: run.error == nil, summary: summary, explained: explained), at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
    }
}
