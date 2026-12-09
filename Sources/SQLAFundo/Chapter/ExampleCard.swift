import AppKit
import SQLCore
import SwiftUI

/// Exemplo executável do capítulo: o SQL num editor, Executar e o resultado logo abaixo. O código
/// editado fica salvo; Restaurar volta ao original.
struct ExampleCard: View {
    @Environment(AppModel.self) private var app
    let example: GuideExample
    let chapter: Chapter

    @State private var output: Output?
    @State private var running = false

    private enum Output {
        case run(ScriptRun, source: String)
        case plan(ScriptRun, source: String)
        case failure(PGError)
    }

    var body: some View {
        let code = app.progress.exampleCode(example.id) ?? example.sql
        let statements = SQLText.split(code)
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                header(mode: effectiveMode(statements))
                CodeEditor(text: codeBinding, marks: marks(for: code), fontSize: Self.fontSize, onRun: { execute(explain: false) })
                    .frame(height: Self.editorHeight(code))
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                actions(edited: code != example.sql, explainable: statements.contains { SQLText.isExplainable($0.text) })
                if let output {
                    outputView(output)
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth(duration: 0.2), value: running)
        .task(id: app.db.isReady) {
            if example.autorun, app.db.isReady, output == nil { execute(explain: false) }
        }
        .onChange(of: app.db.generation) { output = nil }
    }

    private var codeBinding: Binding<String> {
        Binding(
            get: { app.progress.exampleCode(example.id) ?? example.sql },
            set: { app.progress.setExampleCode(example.id, $0, original: example.sql) }
        )
    }

    private func header(mode: RunMode) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(example.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let code = example.expectError {
                Pill(text: "erro esperado", color: Theme.warn, symbol: "exclamationmark.triangle")
                    .help("Este exemplo termina de propósito com o erro \(code).")
            }
            modePill(mode)
        }
    }

    @ViewBuilder private func modePill(_ mode: RunMode) -> some View {
        switch mode {
        case .rollback:
            Pill(text: "desfeito ao final", color: Theme.pass, symbol: "arrow.uturn.backward")
                .help("Roda entre BEGIN e ROLLBACK: edite e rode à vontade, nada fica gravado.")
        case .commit:
            Pill(text: "grava no banco", color: Theme.warn, symbol: "externaldrive")
                .help("Termina em COMMIT: as alterações ficam no banco loja. Para voltar ao original, use Restaurar o banco, no menu do banco.")
        case .raw:
            Pill(text: "o script controla a transação", color: Theme.warn, symbol: "arrow.left.arrow.right")
                .help("O script tem BEGIN/COMMIT próprios ou um comando que não roda em transação, então roda como está e o que ele gravar fica no banco.")
        }
    }

    private func actions(edited: Bool, explainable: Bool) -> some View {
        HStack(spacing: 10) {
            ActionBar {
                Button { execute(explain: false) } label: {
                    HStack(spacing: 6) {
                        Label("Executar", systemImage: "play.fill")
                        KeyHint(keys: "⌘↩")
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                if explainable {
                    Button { execute(explain: true) } label: {
                        Label("Explicar plano", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    .buttonStyle(.glass)
                    .help("Roda o exemplo desfeito ao final e mostra o EXPLAIN ANALYZE da última consulta.")
                }
                if edited {
                    Button { app.progress.setExampleCode(example.id, example.sql, original: example.sql) } label: {
                        Label("Restaurar", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.glass)
                    .help("Volta ao código original do exemplo.")
                }
            }
            .disabled(!app.db.isReady || running)
            Spacer(minLength: 0)
            if running {
                ProgressView().controlSize(.small)
                Button("Interromper") { app.db.cancelRunning() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
            }
        }
        .controlSize(.small)
    }

    @ViewBuilder private func outputView(_ output: Output) -> some View {
        switch output {
        case .run(let run, _):
            RunOutputView(run: run, expectError: example.expectError)
        case .plan(let run, _):
            if let plan = run.plan {
                VStack(alignment: .leading, spacing: 8) {
                    LabelText("Plano")
                    PlanTreeView(plan: plan)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            } else if run.error != nil || run.internalError != nil {
                RunOutputView(run: run, expectError: example.expectError)
            } else {
                Text(run.planError ?? "Não há consulta para explicar neste exemplo.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
        case .failure(let error):
            ErrorBox(error: error)
        }
    }

    /// Linha do erro no editor, enquanto o código ainda é o que rodou.
    private func marks(for code: String) -> [LineMark] {
        switch output {
        case .run(let run, let source), .plan(let run, let source):
            guard source == code, run.error?.code != example.expectError, let mark = run.errorLine(in: source) else { return [] }
            return [mark]
        case .failure, nil:
            return []
        }
    }

    /// O modo que o ScriptRunner vai usar: BEGIN/COMMIT no código ou um comando que não roda em
    /// transação fazem o script rodar como está.
    private func effectiveMode(_ statements: [Statement]) -> RunMode {
        guard example.mode != .raw else { return .raw }
        let raw = statements.contains { SQLText.isTxControl($0.text) || SQLText.needsNoTx($0.text) }
        return raw ? .raw : example.mode
    }

    private func execute(explain: Bool) {
        guard app.db.isReady, !running else { return }
        let sql = app.progress.exampleCode(example.id) ?? example.sql
        let searchPath = app.searchPath(forChapter: chapter.id)
        let mode = example.mode
        let continueOnError = example.continueOnError
        running = true
        Task {
            do {
                if explain {
                    let run = try await app.db.run { c in
                        try ScriptRunner.tryRun(c, sql, searchPath: searchPath, explain: true)
                    }
                    output = .plan(run, source: sql)
                } else {
                    let run = try await app.db.run { c in
                        try ScriptRunner.run(c, sql, searchPath: searchPath, mode: mode, continueOnError: continueOnError)
                    }
                    output = .run(run, source: sql)
                }
            } catch let error as PGError {
                output = .failure(error)
            } catch {
                output = .failure(PGError(message: error.localizedDescription))
            }
            running = false
        }
    }

    private static let fontSize: CGFloat = 12.5
    private static let lineHeight = NSLayoutManager().defaultLineHeight(for: CodePalette.font(fontSize))

    /// Altura do editor pelo número de linhas: de 3 a 18, depois disso ele rola.
    private static func editorHeight(_ code: String) -> CGFloat {
        let lines = code.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        return CGFloat(min(max(lines, 3), 18)) * lineHeight + 26
    }
}
