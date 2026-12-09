import AppKit
import SwiftUI

@main
struct SQLAFundoApp: App {
    @State private var app: AppModel
    @State private var navigator: Navigator
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        let app = AppModel()
        let requested = UserDefaults.standard.string(forKey: "route").flatMap(Route.init(key:))
        let saved = app.progress.state.lastRoute.flatMap(Route.init(key:))
        _app = State(initialValue: app)
        _navigator = State(initialValue: Navigator(start: requested ?? saved ?? .welcome))
    }

    var body: some Scene {
        WindowGroup("SQL a fundo") {
            ContentView()
                .environment(navigator)
                .environment(app)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1100, minHeight: 680)
                .task {
                    delegate.app = app
                    await app.db.start()
                }
                .onChange(of: navigator.route, initial: true) { _, route in app.progress.visit(route) }
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Anterior") { step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("Próximo") { step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            }
        }
    }

    /// ⌥⌘← e ⌥⌘→: capítulo a capítulo no guia, exercício a exercício no playground.
    private func step(_ delta: Int) {
        let exercises = app.book.exercises.map { Route.exercise($0.id) }
        let sequence = exercises.contains(navigator.route) ? exercises : app.catalog.sequence
        guard let i = sequence.firstIndex(of: navigator.route) else { return }
        let j = i + delta
        if sequence.indices.contains(j) { navigator.go(sequence[j]) }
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
