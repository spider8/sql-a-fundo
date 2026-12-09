import SQLCore
import SwiftUI

/// "Plano de execução": uma consulta medida com EXPLAIN (ANALYZE, BUFFERS), a árvore do plano e
/// a leitura dela. Os controles do painel lateral medem de novo sozinhos.
struct PlanView: View {
    @Environment(AppModel.self) private var app

    private var lab: PlanLab { app.planLab }

    private var query: Binding<String> {
        Binding(
            get: { app.progress.planQuery ?? PlanLab.defaultQuery },
            set: { app.progress.planQuery = $0 == PlanLab.defaultQuery ? nil : $0 }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(
                    title: "Plano de execução",
                    subtitle: "O EXPLAIN ANALYZE da consulta, nó a nó. Desligue índices e mude o planner no painel: tudo roda numa transação desfeita ao final."
                )
                queryCard
                planCard
                if let result = lab.run?.last, let st = lab.run?.statements.last(where: { $0.result?.hasRows == true }) {
                    resultCard(result, total: st.total)
                }
                if let plan = lab.run?.plan {
                    reading(plan)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 80)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .clipped()
        .safeAreaInset(edge: .bottom) { actions }
        .animation(.smooth, value: lab.run)
        .task(id: Trigger(controls: lab.controls, ready: app.db.isReady, generation: app.db.generation)) {
            guard app.db.isReady else { return }
            await lab.loadDefaults(db: app.db)
            guard !Task.isCancelled, lab.needsRun(generation: app.db.generation) else { return }
            if lab.run != nil {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            await lab.execute(query.wrappedValue, db: app.db)
        }
    }

    private struct Trigger: Hashable {
        let controls: PlanLab.Controls
        let ready: Bool
        let generation: Int
    }

    private var marks: [LineMark] {
        guard let run = lab.run, lab.source == query.wrappedValue, let mark = run.errorLine(in: query.wrappedValue) else { return [] }
        return [mark]
    }

    private var queryCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    LabelText("Consulta")
                    Pill(text: "EXPLAIN (ANALYZE, BUFFERS)", color: Theme.link)
                    Spacer()
                    Pill(text: "desfeito ao final", color: Theme.secondary, symbol: "arrow.uturn.backward")
                }
                CodeEditor(text: query, marks: marks, onRun: run)
                    .frame(height: 176)
                    .padding(.vertical, 6)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            }
        }
    }

    private var planCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    LabelText("Plano de execução")
                    Spacer()
                    if lab.running { ProgressView().controlSize(.small) }
                    LabelText("loja", color: Theme.tertiary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    LabelText("Leitura", color: Theme.tertiary)
                    Text("De dentro para fora: cada nó entrega linhas ao nó acima dele.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }
                planContent
            }
        }
    }

    @ViewBuilder private var planContent: some View {
        if let run = lab.run {
            if let failure = run.internalError {
                ErrorBox(title: "A consulta não chegou a rodar", message: failure)
            }
            if let e = run.error {
                ErrorBox(error: e, statement: run.errorStatement)
            } else if let plan = run.plan {
                PlanTreeView(plan: plan)
            } else if let planError = run.planError {
                ErrorBox(title: "Não deu para medir o plano", message: planError)
            } else if run.internalError == nil {
                note("O plano aparece quando o script termina numa consulta: SELECT, ou INSERT, UPDATE e DELETE (com ou sem RETURNING).")
            }
        } else if !app.db.isReady {
            note("O plano aparece aqui assim que o PostgreSQL estiver pronto.")
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Medindo a consulta…").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func resultCard(_ result: PGResult, total: Int) -> some View {
        Card(padding: 14) {
            DisclosureGroup {
                ResultGrid(result: result, total: total, maxHeight: 240)
                    .padding(.top, 8)
            } label: {
                LabelText(total == 1 ? "Resultado · 1 linha" : "Resultado · \(Numbers.integer(total)) linhas")
            }
        }
    }

    private func reading(_ plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LabelText("Leitura")
            RichTextView(html: PlanReading.html(plan), size: 15)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }

    private var actions: some View {
        HStack {
            Spacer()
            ActionBar {
                if query.wrappedValue != PlanLab.defaultQuery {
                    Button { app.progress.planQuery = nil } label: {
                        Label("Consulta original", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.glass)
                    .help("Volta à consulta de exemplo")
                }
                if lab.running {
                    Button { app.db.cancelRunning() } label: { Label("Interromper", systemImage: "stop.fill") }
                        .buttonStyle(.glass)
                }
                Button(action: run) {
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
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    private func run() {
        Task { await lab.execute(query.wrappedValue, db: app.db) }
    }
}

/// O painel lateral do plano: índices das tabelas lidas e os parâmetros do planner.
struct PlanInspector: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var lab = app.planLab
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Índices") {
                    indexList(lab)
                    explanation("Desligar um índice o apaga dentro da transação da medição, que é desfeita ao final: nada some de verdade. Sem ele, um Index Scan vira Seq Scan, e o planner pode até trocar a ordem dos joins. Chaves primárias e UNIQUE saem com a constraint.")
                }
                section("Planner") {
                    VStack(spacing: 0) {
                        setting("work_mem", "Memória por operação de sort ou hash") {
                            Stepper {
                                Text(PlannerSettings.memory(lab.settings.workMemKB))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .frame(minWidth: 52, alignment: .trailing)
                            } onIncrement: {
                                lab.settings.workMemKB = PlannerSettings.workMemSteps.first { $0 > lab.settings.workMemKB } ?? lab.settings.workMemKB
                            } onDecrement: {
                                lab.settings.workMemKB = PlannerSettings.workMemSteps.last { $0 < lab.settings.workMemKB } ?? lab.settings.workMemKB
                            }
                        }
                        Divider().overlay(Theme.hairline)
                        setting("random_page_cost", "Custo de uma leitura fora de ordem") {
                            HStack(spacing: 8) {
                                Slider(value: Binding(
                                    get: { lab.settings.randomPageCost },
                                    set: { lab.settings.randomPageCost = ($0 * 10).rounded() / 10 }
                                ), in: 1...8)
                                .controlSize(.small)
                                .frame(width: 96)
                                Text(String(format: "%.1f", lab.settings.randomPageCost))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 28, alignment: .trailing)
                            }
                        }
                        toggle("enable_hashjoin", "Deixa o planner escolher Hash Join", $lab.settings.hashJoin)
                        toggle("enable_mergejoin", "Deixa o planner escolher Merge Join", $lab.settings.mergeJoin)
                        toggle("enable_nestloop", "Deixa o planner escolher Nested Loop", $lab.settings.nestLoop)
                        toggle("enable_seqscan", "Deixa o planner ler a tabela inteira", $lab.settings.seqScan)
                        toggle("enable_indexscan", "Deixa o planner usar Index Scan", $lab.settings.indexScan)
                    }
                    explanation("Valem só para a medição (SET LOCAL). Desligar um enable_* não proíbe o nó: só o deixa caríssimo, e o planner ainda o usa se não houver outro caminho. As tabelas da loja são pequenas, e com poucas páginas o Seq Scan costuma ganhar mesmo havendo índice.")
                }
                Button { lab.restoreDefaults() } label: { Label("Restaurar padrões", systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.glass)
                    .disabled(lab.isDefault)
                if !lab.prep.isEmpty {
                    section("Antes da consulta") {
                        Text(lab.prep)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .animation(.smooth, value: lab.indexes)
    }

    @ViewBuilder private func indexList(_ lab: PlanLab) -> some View {
        if lab.indexes.isEmpty {
            Text(lab.run == nil ? "Execute a consulta para ver os índices das tabelas que ela lê." : "As tabelas deste plano não têm índices.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
        } else {
            let tables = Array(Dictionary(grouping: lab.indexes, by: \.table)).sorted { $0.key < $1.key }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(tables, id: \.key) { table, indexes in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(table)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.tertiary)
                        ForEach(indexes) { index in
                            indexRow(index, lab: lab)
                        }
                    }
                }
            }
        }
    }

    private func indexRow(_ index: PlanIndex, lab: PlanLab) -> some View {
        let on = Binding(get: { !lab.disabledIndexes.contains(index.name) }, set: { lab.setIndex(index, enabled: $0) })
        let used = lab.run?.plan?.root.flattened.contains { $0.node.indexName == index.name } == true
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(index.name)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(on.wrappedValue ? Theme.text : Theme.tertiary)
                        .strikethrough(!on.wrappedValue)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if used {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.pass)
                            .help("O plano atual usa este índice")
                    }
                }
                Text((index.primary ? "PK · " : index.constraint != nil ? "UNIQUE · " : "") + index.definition)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            Toggle(index.name, isOn: on)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .padding(.vertical, 5)
    }

    private func setting<Control: View>(_ name: String, _ detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            control()
        }
        .padding(.vertical, 9)
    }

    private func toggle(_ name: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            Divider().overlay(Theme.hairline)
            setting(name, detail) {
                Toggle(name, isOn: value)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText(title)
            content()
        }
    }
}
