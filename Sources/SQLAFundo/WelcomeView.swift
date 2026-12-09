import SQLCore
import SwiftUI

/// A tela de abertura: uma consulta desfocada ao fundo, três atalhos e os recentes.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                GlassEffectContainer(spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                        readingCard
                        practiceCard
                        ShortcutCard(
                            title: "Editor de consultas",
                            detail: "Escreva SQL contra o banco loja e veja resultado e plano lado a lado.",
                            symbol: "terminal",
                            color: Color(hex: 0x4A8CF7)
                        ) { nav.go(.editor) }
                    }
                }
                .padding(.top, 20)
                recents
                    .frame(width: 660)
                    .padding(.top, 34)
                databaseLine
                    .frame(width: 660, alignment: .leading)
                    .padding(.top, 28)
                    .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .ignoresSafeArea(edges: .top)
        .background(Self.canvas)
    }

    /// O banco por trás de tudo, numa linha: com o painel fora das Boas-vindas, é aqui que ele
    /// aparece.
    private var databaseLine: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(app.db.isReady ? Theme.pass : Theme.warn)
                .frame(width: 6, height: 6)
            Text("PostgreSQL \(app.db.version) embutido · banco loja com \(app.info.storeTables.count) tabelas e \(app.info.extensions.count) extensões · tudo roda numa transação desfeita ao final, salvo quando o exemplo diz o contrário")
                .lineLimit(2)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.tertiary)
    }

    /// O fundo do protótipo; o degradê do topo termina nele.
    private static let canvas = Color(hex: 0x1E1E1E)

    private var hero: some View {
        ZStack {
            Color(hex: 0x20232C)
            HStack(spacing: 64) {
                ForEach(Array(Self.glyphs.enumerated()), id: \.offset) { _, glyph in
                    Text(glyph.0).foregroundStyle(glyph.1)
                }
            }
            .font(.system(size: 300, weight: .bold, design: .monospaced))
            .fixedSize()
            .blur(radius: 34)
            .opacity(0.6)
            .offset(y: 10)
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: Self.canvas, location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 4) {
                Text("SQL a fundo")
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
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
                .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x2E2E30)).frame(height: 1) }
            let visits = app.progress.state.recent.compactMap { v in Route(key: v.route).map { ($0, v.at) } }
            if visits.isEmpty {
                Text("O que você abrir aparece aqui.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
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

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(color.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 20, height: 20)
                        .glassEffect(.regular, in: .circle)
                }
                .padding(.bottom, 16)
                Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let progress {
                    HStack(spacing: 8) {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            .tint(color)
                            .controlSize(.small)
                        Text("\(progress.done) de \(progress.total)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xC8C8CC))
                            .monospacedDigit()
                    }
                    .padding(.top, 8)
                }
            }
            .padding(16)
            .frame(width: 212, height: 172, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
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
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 210, alignment: .leading)
                    .lineLimit(1)
                Text(section)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Spacer()
                Text(when.formatted(.relative(presentation: .named).locale(Locale(identifier: "pt_BR"))))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(hovering ? Color.white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
