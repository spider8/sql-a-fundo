import AppKit
import SQLCore
import SwiftUI

/// Editor livre contra o banco loja: executa desfazendo ao final ou gravando, mede o plano e
/// mostra resultado e plano lado a lado.
struct QueryEditorView: View {
    @Environment(AppModel.self) private var app
    @State private var revealLine: LineReveal?

    private var model: QueryEditorModel { app.queryEditor }

    private var text: Binding<String> {
        Binding(get: { app.progress.editor ?? QueryEditorModel.defaultText }, set: { app.progress.editor = $0 })
    }

    var body: some View {
        VSplitView {
            CodeEditor(text: text, marks: marks, revealLine: revealLine, onRun: execute)
                .frame(minHeight: 140, idealHeight: 280)
                .background(Theme.panel.opacity(0.5))
            VStack(spacing: 0) {
                controls
                Divider().overlay(Theme.hairline)
                output
            }
            .frame(minHeight: 200)
        }
    }

    private var marks: [LineMark] {
        guard let run = model.run, model.source == text.wrappedValue, let mark = run.errorLine(in: text.wrappedValue) else { return [] }
        return [mark]
    }

    private var controls: some View {
        @Bindable var editor = model
        return HStack(spacing: 12) {
            if editor.run?.plan != nil || editor.run?.planError != nil {
                Picker("Saída", selection: $editor.output) {
                    Text("Resultado").tag(QueryEditorModel.Output.result)
                    Text("Plano").tag(QueryEditorModel.Output.plan)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            } else {
                LabelText("Resultado")
            }
            if editor.running { ProgressView().controlSize(.small) }
            Spacer(minLength: 8)
            Picker("Transação", selection: $editor.mode) {
                Text("Desfazer ao final").tag(RunMode.rollback)
                Text("Gravar (COMMIT)").tag(RunMode.commit)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(editor.mode == .commit
                ? "O que o script mudar fica gravado no banco loja (dá para restaurar o banco pelo menu do PostgreSQL)"
                : "O script roda dentro de BEGIN … ROLLBACK: nada fica gravado")
            ActionBar {
                Button(action: explain) { Label("Explicar", systemImage: "chart.bar.doc.horizontal") }
                    .buttonStyle(.glass)
                    .disabled(!app.db.isReady || editor.running)
                    .help("Roda sem gravar e mede o plano da última consulta (EXPLAIN ANALYZE)")
                if editor.running {
                    Button { app.db.cancelRunning() } label: { Label("Interromper", systemImage: "stop.fill") }
                        .buttonStyle(.glass)
                } else {
                    Button(action: execute) {
                        HStack(spacing: 8) {
                            Label("Executar", systemImage: "play.fill")
                            KeyHint(keys: "⌘↩")
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .disabled(!app.db.isReady)
                }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var output: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let failure = model.failure {
                    ErrorBox(title: "Não deu para executar", message: failure)
                } else if let run = model.run {
                    if model.output == .plan {
                        planOutput(run)
                    } else {
                        RunOutputView(run: run, maxHeight: 420)
                        if run.plan == nil, run.planError == nil, model.history.first?.explained == true, run.error == nil {
                            Text("O plano só aparece quando o script termina numa consulta: SELECT, ou INSERT, UPDATE e DELETE.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                } else {
                    placeholder
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .animation(.smooth, value: model.output)
    }

    @ViewBuilder private func planOutput(_ run: ScriptRun) -> some View {
        if let plan = run.plan {
            if let sql = run.planSQL, run.statements.count > 1 {
                HStack(spacing: 6) {
                    LabelText("Plano de", color: Theme.tertiary)
                    Text(SQLText.leadingWords(sql, count: 6))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            PlanTreeView(plan: plan)
                .padding(12)
                .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        } else if let e = run.planError {
            ErrorBox(title: "Não deu para medir o plano", message: e)
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Escreva SQL contra o banco loja e aperte ⌘↩.")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Por padrão tudo roda dentro de uma transação desfeita ao final. Escolha \"Gravar (COMMIT)\" para manter as mudanças, e \"Explicar\" para ver o plano da última consulta. Os nomes das tabelas e colunas estão no painel ao lado.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    private func execute() {
        guard !model.running else { return }
        let sql = text.wrappedValue
        Task {
            await model.execute(sql, db: app.db)
            revealError(in: sql)
        }
    }

    private func explain() {
        guard !model.running else { return }
        let sql = text.wrappedValue
        Task {
            await model.explain(sql, db: app.db)
            revealError(in: sql)
        }
    }

    private func revealError(in sql: String) {
        if let line = model.run?.errorLine(in: sql)?.line { revealLine = LineReveal(line: line) }
    }
}

/// O painel lateral do editor: tabelas e colunas da loja para inserir no texto, e o histórico.
struct QueryEditorInspector: View {
    @Environment(AppModel.self) private var app
    @State private var openTables: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Tabelas da loja") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(app.info.storeTables) { table in
                            tableRow(table)
                        }
                    }
                    Text("Clique num nome para colocá-lo no fim do editor; o menu de contexto copia.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                section("Histórico") {
                    history
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
    }

    private func tableRow(_ table: DatabaseInfo.Table) -> some View {
        let open = Binding(
            get: { openTables.contains(table.key) },
            set: { if $0 { openTables.insert(table.key) } else { openTables.remove(table.key) } }
        )
        return DisclosureGroup(isExpanded: open) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(table.columns, id: \.name) { column in
                    NameButton(name: column.name, insert: insert) {
                        HStack(spacing: 6) {
                            Text(column.name)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.text)
                            if !column.key.isEmpty {
                                Text(column.key)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(column.key.hasPrefix("PK") ? Theme.warn : Theme.link)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(column.type)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Theme.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(.leading, 4)
        } label: {
            NameButton(name: table.name, insert: insert) {
                HStack(spacing: 6) {
                    Image(systemName: "tablecells")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                    Text(table.name)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 6)
                    Text(table.rows == 1 ? "1 linha" : "\(Numbers.integer(table.rows)) linhas")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        let entries = app.queryEditor.history
        if entries.isEmpty {
            Text("As últimas \(QueryEditorModel.historyLimit) execuções aparecem aqui. Clique numa para trazer o texto de volta ao editor.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(entries) { entry in
                    HistoryRow(entry: entry) { app.progress.editor = entry.sql }
                }
            }
            Button("Limpar histórico") { app.queryEditor.clearHistory() }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))
        }
    }

    /// Acrescenta o nome no fim do texto, com um espaço quando ele não terminaria colado.
    private func insert(_ name: String) {
        let current = app.progress.editor ?? QueryEditorModel.defaultText
        let joiner = current.last.map { $0.isWhitespace || "(,.".contains($0) } ?? true ? "" : " "
        app.progress.editor = current + joiner + name
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText(title)
            content()
        }
    }
}

/// Um nome clicável do painel: insere no editor; o menu de contexto também copia.
private struct NameButton<Label: View>: View {
    let name: String
    let insert: (String) -> Void
    @ViewBuilder let label: Label
    @State private var hovered = false

    var body: some View {
        Button { insert(name) } label: {
            label
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .background(hovered ? Color.white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("Inserir \(name) no editor")
        .contextMenu {
            Button("Inserir no editor") { insert(name) }
            Button("Copiar") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(name, forType: .string)
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: QueryHistoryEntry
    let restore: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: restore) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: entry.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(entry.ok ? Theme.pass : Theme.fail)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.firstLine)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 6) {
                        Text(entry.date.formatted(date: .omitted, time: .standard))
                        Text(entry.summary).lineLimit(1)
                        if entry.explained { Text("· plano") }
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(hovered ? Color.white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(entry.sql)
    }
}
