import SQLCore
import SwiftUI

/// A tela de abertura: uma consulta desfocada ao fundo, três atalhos e os recentes.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 32) {
                    HStack(alignment: .top, spacing: 12) {
                        readingCard
                        practiceCard
                        ShortcutCard(
                            title: "Editor de consultas",
                            detail: "Escreva SQL contra o banco loja e veja resultado e plano lado a lado.",
                            symbol: "terminal",
                            color: Catalog.lab
                        ) { nav.go(.editor) }
                    }
                    recents
                    databaseLine
                }
                .frame(width: 660)
                .padding(.top, 20)
                .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        // A imagem do topo vai até a borda da janela: aqui não há barra para proteger do texto.
        .scrollEdgeEffectHidden(true, for: .top)
        .ignoresSafeArea(edges: .top)
        .background(Self.canvas)
    }

    /// O banco por trás de tudo, numa linha: com o painel fora das Boas-vindas, é aqui que ele
    /// aparece.
    private var databaseLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(app.db.isReady ? Theme.pass : Theme.warn)
                .frame(width: 6, height: 6)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
            Text("PostgreSQL \(app.db.version) embutido · banco loja com \(app.info.storeTables.count) tabelas e \(app.info.extensions.count) extensões · tudo roda numa transação desfeita ao final, salvo quando o exemplo diz o contrário")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 10)
    }

    /// O fundo da tela; o degradê do topo termina nele.
    private static let canvas = Color(nsColor: .windowBackgroundColor)
    private static let heroBackdrop = Color.adaptive(dark: 0x20232C, light: 0xE4E8F1)

    private var hero: some View {
        ZStack {
            Self.heroBackdrop
            HStack(spacing: 64) {
                ForEach(Array(Self.glyphs.enumerated()), id: \.offset) { _, glyph in
                    Text(glyph.0).foregroundStyle(glyph.1)
                }
            }
            .font(.system(size: 300, weight: .bold, design: .monospaced))
            .fixedSize()
            .blur(radius: 34)
            .opacity(scheme == .dark ? 0.6 : 0.4)
            .offset(y: 10)
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: Self.canvas, location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 4) {
                Text("SQL a fundo")
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.text)
                Text("da consulta ao disco")
                    .font(.system(size: 18, design: .serif).italic())
                    .foregroundStyle(Theme.prose)
            }
            .offset(y: 30)
        }
        .frame(height: 360)
        .clipped()
        .backgroundExtensionEffect()
        .accessibilityElement(children: .combine)
    }

    /// SELECT * FROM t, cada pedaço na cor do seu tipo de token.
    private static let glyphs: [(String, Color)] = [
        ("SEL", TokenPalette.keyword), ("*", TokenPalette.op), ("FR", TokenPalette.keyword),
        ("t", TokenPalette.identifier), (";", TokenPalette.punctuation),
    ]

    private var readingCard: some View {
        let chapters = app.guide.ordered
        let read = app.progress.state.visitedChapters
        let next = chapters.first { !read.contains($0.id) }
        let done = chapters.filter { read.contains($0.id) }.count
        return ShortcutCard(
            title: done == 0 ? "Começar a ler" : "Continuar lendo",
            detail: next.map { "Próximo: \($0.title)." } ?? "Você passou por todos os capítulos.",
            symbol: "book",
            color: Catalog.fundamentals,
            progress: (done, chapters.count)
        ) { nav.go(.chapter((next ?? chapters[0]).id)) }
    }

    private var practiceCard: some View {
        let exercises = app.book.exercises
        let next = exercises.first { !app.progress.progress($0.id).solved }
        let solved = exercises.filter { app.progress.progress($0.id).solved }.count
        return ShortcutCard(
            title: "Praticar",
            detail: next.map { "Próximo exercício: \($0.title)." } ?? "Todos os exercícios resolvidos.",
            symbol: "chevron.left.forwardslash.chevron.right",
            color: Catalog.exercises,
            progress: (solved, exercises.count)
        ) { nav.go(.exercise((next ?? exercises[0]).id)) }
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabelText("Recentes")
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            let visits = app.progress.state.recent.compactMap { v in Route(key: v.route).map { ($0, v.at) } }
            if visits.isEmpty {
                Text("O que você abrir aparece aqui.")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .padding(10)
            }
            ForEach(visits, id: \.0) { route, date in
                RecentRow(
                    title: app.title(of: route),
                    section: app.section(of: route) ?? "",
                    symbol: symbol(route),
                    when: date
                ) { nav.go(route) }
            }
        }
    }

    private func symbol(_ route: Route) -> String {
        if case .exercise = route { return "chevron.left.forwardslash.chevron.right" }
        return app.catalog.item(for: route)?.item.symbol ?? "doc"
    }
}

private struct ShortcutCard: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color
    var progress: (done: Int, total: Int)?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .environment(\.colorScheme, .light)
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 20, height: 20)
                        .background(Theme.fill, in: .circle)
                }
                .padding(.bottom, 14)
                .accessibilityHidden(true)
                Text(title).font(.headline).foregroundStyle(Theme.text)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .lineSpacing(2)
                    .lineLimit(3)
                Spacer(minLength: 0)
                if let progress {
                    HStack(spacing: 8) {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            .tint(color)
                            .controlSize(.small)
                        Text("\(progress.done) de \(progress.total)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: 172)
            .card(fill: hovering ? Theme.selection : Theme.fill)
            .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

private struct RecentRow: View {
    let title: String
    let section: String
    let symbol: String
    let when: Date
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 210, alignment: .leading)
                    .lineLimit(1)
                Text(section)
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Spacer()
                Text(when.formatted(.relative(presentation: .named).locale(Locale(identifier: "pt_BR"))))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(hovering ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
