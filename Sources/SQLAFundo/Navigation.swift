import Observation
import SwiftUI

enum Route: Hashable {
    case welcome
    /// Um capítulo do guia (c01…c33).
    case chapter(String)
    /// Um exercício do playground.
    case exercise(String)
    case editor
    case plan
    case concurrency
    case schema
}

extension Route {
    /// Forma em texto, para salvar a última tela e abrir uma tela pela linha de comando
    /// (`-route chapter:c01`).
    var key: String {
        switch self {
        case .welcome: "welcome"
        case .chapter(let id): "chapter:" + id
        case .exercise(let id): "exercise:" + id
        case .editor: "editor"
        case .plan: "plan"
        case .concurrency: "concurrency"
        case .schema: "schema"
        }
    }

    init?(key: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("welcome", 1): self = .welcome
        case ("editor", 1): self = .editor
        case ("plan", 1): self = .plan
        case ("concurrency", 1): self = .concurrency
        case ("schema", 1): self = .schema
        case ("chapter", 2): self = .chapter(parts[1])
        case ("exercise", 2): self = .exercise(parts[1])
        default: return nil
        }
    }
}

/// Histórico de navegação com voltar e avançar, como no Language Model Builder.
@MainActor
@Observable
final class Navigator {
    private(set) var route: Route
    /// Seção (ou título) do capítulo aberto para onde rolar; quem rola limpa.
    var anchor: String?
    private var back: [Route] = []
    private var forward: [Route] = []

    init(start: Route = .welcome) {
        route = start
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    func go(_ next: Route, anchor: String? = nil) {
        self.anchor = anchor
        guard next != route else { return }
        back.append(route)
        forward.removeAll()
        route = next
    }

    func goBack() {
        guard let previous = back.popLast() else { return }
        forward.append(route)
        route = previous
    }

    func goForward() {
        guard let next = forward.popLast() else { return }
        back.append(route)
        route = next
    }
}
