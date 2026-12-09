import SQLCore
import SwiftUI

struct NavItem: Identifiable, Hashable {
    let route: Route
    let title: String
    let symbol: String
    var id: Route { route }
}

struct NavSection: Identifiable {
    let title: String
    let color: Color
    let items: [NavItem]
    var id: String { title }
}

/// O que a barra lateral lista: as oito partes do guia, os exercícios e o laboratório.
struct Catalog {
    /// Cores das famílias do protótipo: Fundamentos, Consultas, Por dentro, Laboratório.
    static let fundamentals = Color(hex: 0xF5A04A)
    static let queries = Color(hex: 0x4CC9C0)
    static let internals = Color(hex: 0xBF8CF5)
    static let lab = Color(hex: 0x4A9CF5)
    static let exercises = Color(hex: 0x5BC98A)

    let parts: [NavSection]
    let tools: NavSection
    /// Capítulos e ferramentas na ordem de leitura, para "Capítulo 3 · 3 de 33" e ⌘← ⌘→.
    let sequence: [Route]

    init(guide: Guide) {
        parts = guide.parts.enumerated().map { index, part in
            NavSection(
                title: part.title,
                color: Self.color(ofPart: index),
                items: guide.chapters(inPart: index).map {
                    NavItem(route: .chapter($0.id), title: $0.title, symbol: Self.symbol(ofPart: index))
                }
            )
        }
        tools = NavSection(title: "Laboratório", color: Self.lab, items: [
            NavItem(route: .editor, title: "Editor de consultas", symbol: "terminal"),
            NavItem(route: .plan, title: "Plano de execução", symbol: "point.3.connected.trianglepath.dotted"),
            NavItem(route: .concurrency, title: "Lab de concorrência", symbol: "arrow.triangle.branch"),
            NavItem(route: .schema, title: "Esquema da loja", symbol: "tablecells"),
        ])
        sequence = guide.ordered.map { .chapter($0.id) } + [.plan, .concurrency]
    }

    /// I Fundamentos e III Modelagem são a base; II é consulta; IV a VI, o motor por dentro;
    /// VII e VIII, operação, na cor do laboratório.
    static func color(ofPart index: Int) -> Color {
        switch index {
        case 0, 2: fundamentals
        case 1: queries
        case 3, 4, 5: internals
        default: lab
        }
    }

    static func symbol(ofPart index: Int) -> String {
        ["square.grid.3x3", "magnifyingglass", "square.stack.3d.up", "gauge.with.dots.needle.67percent",
         "arrow.left.arrow.right", "cpu", "gearshape.2", "shippingbox"][min(index, 7)]
    }

    func item(for route: Route) -> (section: NavSection, item: NavItem)? {
        for section in parts + [tools] {
            if let item = section.items.first(where: { $0.route == route }) { return (section, item) }
        }
        return nil
    }

    func color(for route: Route) -> Color {
        if case .exercise = route { return Self.exercises }
        return item(for: route)?.section.color ?? Theme.link
    }

    /// Posição na sequência de leitura, contando de 1.
    func position(of route: Route) -> Int? {
        sequence.firstIndex(of: route).map { $0 + 1 }
    }
}
