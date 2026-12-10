import AppKit
import SwiftUI

@main
struct SQLAFundoApp: App {
    @State private var app: AppModel
    @State private var navigator: Navigator
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("showInspector") private var showInspector = true

    init() {
        // `-appearance light`, `dark`, `light-hc` ou `dark-hc` na linha de comando, para conferir
        // as telas em cada aparência sem mexer nos Ajustes do Sistema. Sem ele, segue o sistema.
        let names: [String: NSAppearance.Name] = [
            "light": .aqua, "dark": .darkAqua,
            "light-hc": .accessibilityHighContrastAqua, "dark-hc": .accessibilityHighContrastDarkAqua,
        ]
        if let key = UserDefaults.standard.string(forKey: "appearance"), let name = names[key] {
            NSApplication.shared.appearance = NSAppearance(named: name)
        }
        let app = AppModel()
        let requested = UserDefaults.standard.string(forKey: "route").flatMap(Route.init(key:))
        let saved = app.progress.state.lastRoute.flatMap(Route.init(key:))
        _app = State(initialValue: app)
        // Uma rota para um capítulo ou exercício que não existe mais abriria uma tela em branco.
        let navigator = Navigator(start: [requested, saved].compactMap { $0 }.first(where: app.has) ?? .welcome)
        // `-anchor c01-3` (seção) ou `-anchor c01-e3` (exemplo, exercício, pergunta) rola o capítulo
        // aberto por `-route` até lá.
        navigator.anchor = UserDefaults.standard.string(forKey: "anchor")
        _navigator = State(initialValue: navigator)
        // `-window 1160x680` abre a janela num tamanho, para conferir o mínimo sem arrastar a borda.
        let size = (UserDefaults.standard.string(forKey: "window") ?? "").split(separator: "x").compactMap { Double($0) }
        if size.count == 2 { LaunchWindow.open(at: NSSize(width: size[0], height: size[1])) }
    }

    var body: some Scene {
        // Com id fixo, a janela salva continua reconhecível depois de uma atualização. Sem ele o
        // identificador sai do tipo da view, muda a cada modificador novo, e o macOS "restaura"
        // uma janela que não existe: o app abre sem janela nenhuma.
        WindowGroup("SQL a fundo", id: "main") {
            ContentView()
                .environment(navigator)
                .environment(app)
                // Barra lateral (260) + conteúdo (560) + painel (340). Com 1100 a conta não fechava e
                // a barra lateral ficava com 30 pt para fora da janela.
                .frame(minWidth: 1160, minHeight: 680)
                .task {
                    delegate.app = app
                    await app.db.start()
                    await app.runLaunchTest(on: navigator.route)
                }
                .onChange(of: navigator.route, initial: true) { _, route in app.progress.visit(route) }
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                Button("Zerar o progresso…") { app.confirmingProgressReset = true }
            }
            CommandGroup(after: .sidebar) {
                Button(showInspector ? "Esconder o painel" : "Mostrar o painel") { showInspector.toggle() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                    .disabled(navigator.route == .welcome)
            }
            CommandMenu("Navegar") {
                Button("Voltar") { navigator.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(!navigator.canGoBack)
                Button("Avançar") { navigator.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(!navigator.canGoForward)
                Divider()
                Button("Anterior") { step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(neighbor(-1) == nil)
                Button("Próximo") { step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(neighbor(1) == nil)
                Divider()
                Button("Boas-vindas") { navigator.go(.welcome) }
                ForEach(app.catalog.tools.items) { item in
                    Button(item.title) { navigator.go(item.route) }
                }
                if case .chapter(let id) = navigator.route {
                    let read = app.progress.state.visitedChapters.contains(id)
                    Divider()
                    Button(read ? "Marcar o capítulo como não lido" : "Marcar o capítulo como lido") {
                        app.progress.setRead(id, !read)
                    }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                }
            }
            ExerciseCommands()
            CommandMenu("Banco") {
                Button("Restaurar o banco loja…") { app.confirmingStoreReset = true }
                    .disabled(!app.db.isReady)
                Button("Interromper a consulta") { app.db.cancelRunning() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(app.db.busy == 0)
                if case .failed = app.db.status {
                    Divider()
                    Button("Tentar iniciar de novo") { Task { await app.db.start() } }
                }
            }
        }
    }

    /// ⌥⌘← e ⌥⌘→: capítulo a capítulo no guia, exercício a exercício no playground.
    private func step(_ delta: Int) {
        if let next = neighbor(delta) { navigator.go(next) }
    }

    private func neighbor(_ delta: Int) -> Route? {
        let exercises = app.book.exercises.map { Route.exercise($0.id) }
        let sequence = exercises.contains(navigator.route) ? exercises : app.catalog.sequence
        guard let i = sequence.firstIndex(of: navigator.route), sequence.indices.contains(i + delta) else { return nil }
        return sequence[i + delta]
    }
}

/// O tamanho pedido por `-window`, aplicado à primeira janela que aparecer.
@MainActor
private enum LaunchWindow {
    private static var pending: NSSize?

    static func open(at size: NSSize) {
        pending = size
        // Na primeira atualização da janela, e não quando ela vira a principal: aberto em segundo
        // plano, o app nunca recebe esse aviso.
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            Task { @MainActor in
                guard let size = pending, window.canBecomeMain else { return }
                pending = nil
                // Nunca abaixo do mínimo que a janela aceita ao arrastar.
                let least = window.contentMinSize
                window.setContentSize(NSSize(width: max(size.width, least.width), height: max(size.height, least.height)))
            }
        }
    }
}

/// O que o menu Exercício aciona na tela do exercício aberto.
struct ExerciseActions {
    let test: () -> Void
    let showSolution: () -> Void
    /// Sem valor quando o código já é o inicial.
    let reset: (() -> Void)?
}

extension FocusedValues {
    @Entry var exerciseActions: ExerciseActions?
}

/// Os botões da barra do exercício, também no menu. Fora de um exercício os itens ficam
/// desligados, e item desligado deixa o ⌘↩ passar para o editor do capítulo.
private struct ExerciseCommands: Commands {
    @FocusedValue(\.exerciseActions) private var actions

    var body: some Commands {
        CommandMenu("Exercício") {
            Button("Rodar os testes") { actions?.test() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(actions == nil)
            Divider()
            Button("Ver a solução…") { actions?.showSolution() }
                .disabled(actions == nil)
            Button("Restaurar o código inicial…") { actions?.reset?() }
                .disabled(actions?.reset == nil)
        }
    }
}

/// Antes de sair, o laboratório de concorrência desfaz o que as sessões A e B mudaram em loja e o
/// servidor é parado. Se algo travar, o app sai mesmo assim depois de 3 s.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var app: AppModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app else { return .terminateNow }
        var replied = false
        let reply = {
            guard !replied else { return }
            replied = true
            app.db.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task { @MainActor in
            await app.concurrencyLab.finish()
            reply()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MainActor.assumeIsolated { reply() } }
        return .terminateLater
    }
}
