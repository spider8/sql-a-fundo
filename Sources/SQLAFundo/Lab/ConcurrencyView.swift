import Observation
import SQLCore
import SwiftUI

/// O laboratório de concorrência: duas sessões ao vivo no banco loja, lado a lado numa linha do
/// tempo, com as versões físicas da linha disputada embaixo.
struct ConcurrencyView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var lab = app.concurrencyLab
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(lab)
                ConcurrencyBanner(lab: lab)
                if lab.mode == .free {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(ConcurrencyLab.Side.allCases, id: \.self) { side in
                            FreeSessionCard(lab: lab, side: side)
                        }
                    }
                    .disabled(!app.db.isReady)
                }
                ConcurrencyTimeline(lab: lab)
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                ConcurrencyControls(lab: lab)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .disabled(!app.db.isReady)
        }
        .onAppear { lab.bind(app.db) }
        .onDisappear { lab.reset() }
        .onChange(of: app.db.generation) { lab.reset(restore: false) }
        .animation(.smooth, value: lab.mode)
    }

    private func header(_ lab: ConcurrencyLab) -> some View {
        @Bindable var lab = lab
        return VStack(alignment: .leading, spacing: 12) {
            ScreenHeader(
                title: lab.mode == .scenario ? lab.scenario.title : "Sessões livres",
                subtitle: lab.mode == .scenario
                    ? lab.scenario.summary
                    : "Escreva nas duas sessões e veja quem espera quem. O que for confirmado com COMMIT fica no banco loja."
            ) {
                Picker("Modo", selection: $lab.mode) {
                    ForEach(ConcurrencyLab.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            // Os dois seletores lado a lado não cabem na largura mínima da janela.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { pickers(lab) }
                VStack(alignment: .leading, spacing: 8) { pickers(lab) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .controlSize(.small)
        }
    }

    @ViewBuilder private func pickers(_ lab: ConcurrencyLab) -> some View {
        @Bindable var lab = lab
        if lab.mode == .scenario {
            Picker("Roteiro", selection: $lab.scenario) {
                ForEach(ConcurrencyScenario.all) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        Picker("Isolamento", selection: $lab.isolation) {
            ForEach(ConcurrencyLab.Isolation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help(lab.mode == .scenario ? "Nível usado no BEGIN dos roteiros" : "Nível usado pelo botão BEGIN")
    }
}

/// Passo, Reproduzir e Recomeçar, na barra flutuante da tela.
struct ConcurrencyControls: View {
    let lab: ConcurrencyLab

    var body: some View {
        ActionBar {
            Button { lab.reset() } label: {
                Label("Recomeçar", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.glass)
            .help("Desfaz as duas transações, devolve os valores originais e fecha as conexões")
            if lab.mode == .scenario {
                Button { lab.step() } label: {
                    Label {
                        HStack(spacing: 6) {
                            Text("Passo")
                            KeyHint(keys: "⌘↩")
                        }
                    } icon: {
                        Image(systemName: "forward.frame.fill")
                    }
                }
                .buttonStyle(.glass)
                .disabled(!lab.canStep || lab.playing)
                .keyboardShortcut(.return, modifiers: .command)
                Button { lab.togglePlay() } label: {
                    Label(lab.playing ? "Pausar" : "Reproduzir", systemImage: lab.playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .disabled(!lab.playing && lab.cursor >= lab.entries.count)
            }
        }
    }
}

/// O aviso de quem está bloqueado, como no protótipo, ou de um problema com as conexões.
private struct ConcurrencyBanner: View {
    let lab: ConcurrencyLab

    var body: some View {
        if let problem = lab.problem {
            ErrorBox(title: "O laboratório parou", message: problem)
        } else if let entry = lab.entries.first(where: \.isWaiting), case .waiting(let blockers) = entry.state {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.link)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().strokeBorder(Theme.link, lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sessão \(entry.side.rawValue) bloqueada em t\(entry.id + 1)")
                        .font(.system(size: 13, weight: .bold))
                    Text(detail(entry.side, blockers))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                ConcurrencyLocksButton(lab: lab)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.link.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.link.opacity(0.25)))
            .transition(.opacity)
        }
    }

    private func detail(_ side: ConcurrencyLab.Side, _ blockers: [Int32]) -> String {
        let names = blockers.map { pid in
            lab.side(ofPID: pid).map { "a sessão \($0.rawValue) (pid \(pid))" } ?? "outra conexão (pid \(pid))"
        }
        guard !names.isEmpty else { return "Ela espera um lock que outra transação segura." }
        let table = lab.watch.table
        return "Ela espera o lock que \(names.joined(separator: " e ")) segura em \(table), até a transação de lá terminar. pg_blocking_pids diz quem é."
    }
}

/// "Ver pg_locks": abre os locks das duas sessões num popover, lidos na hora.
struct ConcurrencyLocksButton: View {
    let lab: ConcurrencyLab
    @State private var open = false
    @State private var result: Result<PGResult, PGError>?

    var body: some View {
        Button {
            result = nil
            open = true
        } label: {
            Label("Ver pg_locks", systemImage: "arrow.up.right")
                .labelStyle(TrailingIconLabel())
                .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(.link)
        .disabled(lab.pids.isEmpty)
        .help("Os locks que as sessões A e B pediram ou seguram agora")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                LabelText("pg_locks · sessões A e B")
                switch result {
                case nil:
                    ProgressView().controlSize(.small)
                case .success(let r):
                    ResultGrid(result: r, maxHeight: 360)
                case .failure(let e):
                    ErrorBox(error: e)
                }
                Text("granted = false é quem está na fila. transactionid é o lock que cada transação segura no próprio xid: quem espera uma linha alterada espera por ele.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(minWidth: 560, maxWidth: 760, alignment: .leading)
            .task { result = await lab.fetchLocks() }
        }
    }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.system(size: 10, weight: .bold))
        }
    }
}

/// Um editor por sessão no modo livre, com BEGIN/COMMIT/ROLLBACK à mão.
private struct FreeSessionCard: View {
    let lab: ConcurrencyLab
    let side: ConcurrencyLab.Side

    var body: some View {
        let text = Binding(get: { lab.freeSQL[side] ?? "" }, set: { lab.freeSQL[side] = $0 })
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    LabelText("Sessão \(side.rawValue)", color: side.tint)
                    Spacer()
                    SessionStatePill(lab: lab, side: side)
                }
                CodeEditor(text: text, lineNumbers: false, fontSize: 12) { lab.run(side, text.wrappedValue) }
                    .frame(height: 92)
                    .editorFrame()
                HStack {
                    ActionBar(spacing: 6) {
                        Button("BEGIN") { lab.begin(side) }
                            .help("BEGIN ISOLATION LEVEL \(lab.isolation.rawValue)")
                        Button("COMMIT") { lab.run(side, "COMMIT;") }
                        Button("ROLLBACK") { lab.run(side, "ROLLBACK;") }
                    }
                    .buttonStyle(.glass)
                    Spacer()
                    Button { lab.run(side, text.wrappedValue) } label: {
                        Label {
                            HStack(spacing: 6) {
                                Text("Executar")
                                KeyHint(keys: "⌘↩")
                            }
                        } icon: {
                            Image(systemName: "play.fill")
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                }
                .controlSize(.small)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .disabled(lab.isBusy(side))
            }
        }
    }
}

/// Em que pé a sessão está, segundo `pg_stat_activity`.
struct SessionStatePill: View {
    let lab: ConcurrencyLab
    let side: ConcurrencyLab.Side

    var body: some View {
        if let state = describe() {
            Pill(text: state.0, color: state.1)
        }
    }

    private func describe() -> (String, Color)? {
        if let i = lab.running[side] {
            return lab.entries[i].isWaiting ? ("esperando lock", Theme.warn) : ("executando", Theme.link)
        }
        switch lab.states[side] {
        case "idle": return ("fora de transação", Theme.secondary)
        case "idle in transaction": return ("em transação", Theme.link)
        case "idle in transaction (aborted)": return ("transação abortada", Theme.fail)
        case nil: return lab.pids.isEmpty ? nil : ("conectada", Theme.secondary)
        case let state?: return (state, Theme.secondary)
        }
    }
}

extension ConcurrencyLab.Side {
    var tint: Color { self == .a ? TokenPalette.identifier : TokenPalette.keyword }
}

/// O painel da direita: roteiro, isolamento com o que esperar de cada nível e a explicação.
struct ConcurrencyInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav

    var body: some View {
        @Bindable var lab = app.concurrencyLab
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if lab.mode == .scenario {
                    section("Roteiro") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(ConcurrencyScenario.all) { s in
                                ScenarioRow(scenario: s, selected: s == lab.scenario) { lab.scenario = s }
                            }
                        }
                    }
                    Text(progress(lab))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }

                section("Isolamento") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(ConcurrencyLab.Isolation.allCases, id: \.self) { level in
                            IsolationRow(
                                level: level,
                                outcome: lab.mode == .scenario ? lab.scenario.outcomes[level] : Self.freeOutcomes[level],
                                selected: level == lab.isolation
                            ) { lab.isolation = level }
                        }
                    }
                }

                if lab.mode == .scenario {
                    section("O que acontece") {
                        RichTextView(html: lab.scenario.explanation, size: 14)
                    }
                    Button("Ler o capítulo \(lab.scenario.chapter.title)") {
                        nav.go(.chapter(lab.scenario.chapter.id))
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 13))
                    Text("Cada roteiro roda em transações de verdade no banco loja. Ao terminar, ou ao recomeçar, os valores alterados voltam ao original.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    section("Como usar") {
                        RichTextView(html: Self.freeHelp, size: 14)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
        }
        .onAppear { lab.bind(app.db) }
    }

    private func progress(_ lab: ConcurrencyLab) -> String {
        if lab.isFinished { return "Roteiro concluído. Troque o isolamento e reproduza de novo." }
        if lab.cursor == 0 { return "\(lab.entries.count) passos. Passo avança um de cada vez." }
        return "Passo t\(lab.cursor) de t\(lab.entries.count)."
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText(title)
            content()
        }
    }

    private static let freeOutcomes: [ConcurrencyLab.Isolation: String] = [
        .readCommitted: "Cada comando vê o que estava confirmado quando começou. É o padrão do PostgreSQL.",
        .repeatableRead: "A transação vê uma foto só, tirada no primeiro comando. Alterar uma linha que mudou depois da foto dá 40001.",
        .serializable: "Como REPEATABLE READ, e o PostgreSQL ainda aborta com 40001 combinações que não teriam um resultado em série.",
    ]

    private static let freeHelp = """
        <p>Cada editor é uma conexão própria ao banco loja. Use <b>BEGIN</b> para abrir uma transação no nível escolhido, rode comandos com <b>Executar</b> (⌘↩) e termine com <b>COMMIT</b> ou <b>ROLLBACK</b>.</p>
        <p>Um comando que precisa de um lock que a outra sessão segura fica esperando, e a outra sessão continua livre. O painel de versões mostra as tuplas do produto escolhido direto da página, com <code>pageinspect</code>.</p>
        <p><b>Recomeçar</b> desfaz as transações abertas e fecha as conexões. O que já foi confirmado fica: para voltar ao original, use Restaurar o banco, no estado do banco na barra.</p>
        """
}

private struct ScenarioRow: View {
    let scenario: ConcurrencyScenario
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(scenario.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Theme.text : Theme.prose)
                Text(scenario.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct IsolationRow: View {
    let level: ConcurrencyLab.Isolation
    let outcome: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(selected ? Theme.link : Theme.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(level.rawValue)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(selected ? Theme.text : Theme.secondary)
                    if let outcome {
                        Text(outcome)
                            .font(.system(size: 13))
                            .foregroundStyle(selected ? Theme.prose : Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
