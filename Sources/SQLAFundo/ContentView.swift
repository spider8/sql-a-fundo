import SwiftUI

struct ContentView: View {
    @Environment(Navigator.self) private var nav
    @Environment(AppModel.self) private var app
    @AppStorage("showInspector") private var showInspector = true

    var body: some View {
        // As Boas-vindas ocupam a janela toda, como no app de referência: sem painel e sem barra
        // de navegação sobre a imagem. A preferência do painel não muda por isso.
        let welcome = nav.route == .welcome
        NavigationSplitView {
            Sidebar()
        } detail: {
            DetailView(route: nav.route)
                .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) { DatabaseBanner() }
        }
        // Aplicado ao split view, e não ao detalhe, o painel vira uma coluna de altura total em
        // vidro, com a sua parte da barra de ferramentas por cima, como no app de referência.
        .inspector(isPresented: Binding(get: { showInspector && !welcome }, set: { showInspector = $0 })) {
            InspectorView(route: nav.route)
                .inspectorColumnWidth(min: 280, ideal: 340, max: 460)
                .background { BehindWindowMaterial().ignoresSafeArea() }
                .toolbar {
                    if !welcome {
                        ToolbarSpacer(.flexible)
                        ToolbarItemGroup(placement: .primaryAction) {
                            if case .chapter(let id) = nav.route { ReadToggle(chapter: id) }
                            inspectorToggle
                        }
                    }
                }
        }
        .toolbar {
            if !welcome {
                ToolbarItemGroup(placement: .navigation) {
                    Button { nav.goBack() } label: { Image(systemName: "chevron.left") }
                        .disabled(!nav.canGoBack)
                        .help("Voltar")
                        .keyboardShortcut("[", modifiers: .command)
                    Button { nav.goForward() } label: { Image(systemName: "chevron.right") }
                        .disabled(!nav.canGoForward)
                        .help("Avançar")
                        .keyboardShortcut("]", modifiers: .command)
                }
                ToolbarItem(placement: .navigation) {
                    Breadcrumb(route: nav.route)
                }
                .sharedBackgroundVisibility(.hidden)
                // Como no protótipo, o estado do banco fica ao lado do título.
                ToolbarItem(placement: .navigation) {
                    DatabaseStatusButton()
                }
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }

    private var inspectorToggle: some View {
        Button { showInspector.toggle() } label: {
            Label(showInspector ? "Esconder o painel" : "Mostrar o painel", systemImage: "book.pages")
                .symbolVariant(showInspector ? .fill : .none)
                .foregroundStyle(showInspector ? Theme.link : .primary)
        }
        .labelStyle(.iconOnly)
        .help(showInspector ? "Esconder o painel" : "Mostrar o painel")
        .keyboardShortcut("0", modifiers: [.command, .option])
    }
}

/// O ✓ ao lado do botão do painel: marca o capítulo como lido, como no app de referência.
private struct ReadToggle: View {
    @Environment(AppModel.self) private var app
    let chapter: String

    var body: some View {
        let read = app.progress.state.visitedChapters.contains(chapter)
        Button { app.progress.setRead(chapter, !read) } label: {
            Label(read ? "Marcar como não lido" : "Marcar como lido", systemImage: "checkmark.circle")
                .symbolVariant(read ? .fill : .none)
                .foregroundStyle(read ? Theme.pass : .primary)
        }
        .labelStyle(.iconOnly)
        .help(read ? "Lido. Clique para marcar como não lido" : "Marcar como lido")
    }
}

private struct Breadcrumb: View {
    @Environment(AppModel.self) private var app
    let route: Route

    var body: some View {
        HStack(spacing: 6) {
            if let parent = app.section(of: route) {
                Text(parent).foregroundStyle(Theme.secondary)
                Image(systemName: "chevron.compact.right").foregroundStyle(Theme.tertiary)
            }
            Text(app.title(of: route)).fontWeight(.semibold)
            if let n = app.catalog.position(of: route) {
                Text("\(n) de \(app.catalog.sequence.count)")
                    .foregroundStyle(Theme.tertiary)
                    .monospacedDigit()
                    .padding(.leading, 4)
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
        .padding(.horizontal, 6)
    }
}

/// "loja · PostgreSQL 18 · pronto" na barra. Abre um popover com o estado do banco e as ações.
private struct DatabaseStatusButton: View {
    @Environment(AppModel.self) private var app
    @State private var open = false
    @State private var confirmReset = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text("loja").font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(app.db.shortStatus).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                if app.db.busy > 0 { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 4)
            .fixedSize()
        }
        .help("Banco loja no PostgreSQL embutido")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle().fill(dotColor).frame(width: 8, height: 8)
                    Text(app.db.statusText).font(.system(size: 13, weight: .semibold))
                }
                Text("Exemplos e o editor rodam no banco loja. As correções usam uma cópia nova do banco original a cada verificação.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ActionBar {
                    Button("Restaurar o banco…") { confirmReset = true }
                        .disabled(!app.db.isReady)
                    Button("Interromper consulta") { app.db.cancelRunning() }
                        .disabled(app.db.busy == 0)
                    if case .failed = app.db.status {
                        Button("Tentar de novo") { Task { await app.db.start() } }
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(16)
            .frame(width: 320)
        }
        .confirmationDialog("Restaurar o banco loja?", isPresented: $confirmReset) {
            Button("Restaurar", role: .destructive) { Task { try? await app.db.resetStore() } }
        } message: {
            Text("Tudo o que foi gravado com COMMIT no banco loja é descartado e ele volta ao estado original. Seu progresso no guia continua.")
        }
    }

    private var dotColor: Color {
        switch app.db.status {
        case .ready: Theme.pass
        case .starting: Theme.warn
        case .failed: Theme.fail
        }
    }
}

/// Aviso flutuante enquanto o banco sobe pela primeira vez, ou quando ele falhou.
private struct DatabaseBanner: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        switch app.db.status {
        case .ready:
            EmptyView()
        case .starting(let step, let fraction):
            HStack(spacing: 12) {
                ProgressView(value: fraction).frame(width: 120)
                Text(step).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .capsule)
            .padding(.top, 12)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                Label("O PostgreSQL não subiu", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.fail)
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Tentar de novo") { Task { await app.db.start() } }.buttonStyle(.glass)
            }
            .padding(16)
            .frame(maxWidth: 560, alignment: .leading)
            .glassEffect(.regular.tint(Theme.fail.opacity(0.12)), in: .rect(cornerRadius: Theme.cardRadius))
            .padding(.top, 12)
        }
    }
}

struct DetailView: View {
    @Environment(AppModel.self) private var app
    let route: Route

    var body: some View {
        switch route {
        case .welcome:
            WelcomeView()
        case .chapter(let id):
            if let chapter = app.guide.chapter(id: id) {
                ChapterView(chapter: chapter).id(id)
            }
        case .exercise(let id):
            if let ex = app.book.exercise(id: id) {
                ExerciseView(session: app.session(for: ex)).id(id)
            }
        case .editor:
            QueryEditorView()
        case .plan:
            PlanView()
        case .concurrency:
            ConcurrencyView()
        case .schema:
            SchemaView()
        }
    }
}

struct InspectorView: View {
    @Environment(AppModel.self) private var app
    let route: Route

    var body: some View {
        switch route {
        case .welcome:
            EmptyView()
        case .chapter(let id):
            if let chapter = app.guide.chapter(id: id) { ChapterInspector(chapter: chapter).id(id) }
        case .exercise(let id):
            if let ex = app.book.exercise(id: id) { ExerciseInspector(session: app.session(for: ex)).id(id) }
        case .editor:
            QueryEditorInspector()
        case .plan:
            PlanInspector()
        case .concurrency:
            ConcurrencyInspector()
        case .schema:
            SchemaInspector()
        }
    }
}
