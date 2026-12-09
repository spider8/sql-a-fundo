import Observation
import SQLCore
import SwiftUI

/// Um capítulo do guia: texto em serifa numa coluna de leitura, com exemplos executáveis,
/// exercícios, perguntas e laboratórios no meio. Cada seção e cada bloco é uma linha de uma
/// pilha preguiçosa: capítulos têm centenas de blocos e dezenas de editores.
struct ChapterView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav
    let chapter: Chapter

    var body: some View {
        let rows = ReaderRow.rows(of: chapter)
        let color = app.catalog.color(for: .chapter(chapter.id))
        ScrollViewReader { proxy in
            ScrollView {
                // Coluna de leitura centrada; cartões, figuras, tabelas e código saem dela para os
                // dois lados, como no app de referência.
                LazyVStack(spacing: 20) {
                    ChapterHeader(chapter: chapter, color: color)
                        .frame(maxWidth: Theme.measure, alignment: .leading)
                        .id(ReaderRow.top)
                    ForEach(rows) { row in
                        switch row.content {
                        case .section(let section, let number):
                            SectionTitle(number: number, title: section.title, color: color)
                                .frame(maxWidth: Theme.measure, alignment: .leading)
                        case .block(let block, let figure):
                            BlockView(block: block, chapter: chapter, figureNumber: figure)
                                .frame(maxWidth: block.isWide ? .infinity : Theme.measure, alignment: .leading)
                        }
                    }
                    ChapterFooter(chapter: chapter)
                        .padding(.top, 36)
                        .onAppear { app.progress.markVisited(chapter.id) }
                }
                .scrollTargetLayout()
                .frame(maxWidth: Theme.pageWidth)
                .padding(.horizontal, 40)
                .padding(.top, 28)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity)
            }
            .scrollEdgeEffectStyle(.hard, for: .top)
            .onScrollTargetVisibilityChange(idType: String.self) { visible in
                ReadingPosition.shared.update(chapter: chapter.id, section: ReaderRow.topSection(of: visible, in: rows))
            }
            .onChange(of: nav.anchor, initial: true) { _, anchor in
                guard let anchor else { return }
                nav.anchor = nil
                // A pilha preguiçosa só mede as linhas quando passa por elas: a primeira rolagem
                // chega perto, a segunda acerta depois que as linhas do caminho ganharam altura.
                Task { @MainActor in
                    proxy.scrollTo(anchor, anchor: .top)
                    try? await Task.sleep(for: .milliseconds(150))
                    proxy.scrollTo(anchor, anchor: .top)
                }
            }
        }
        .environment(\.openURL, OpenURLAction { url in follow(url) })
    }

    /// Links internos do guia: "#c03" abre um capítulo, "#c04-5" uma seção.
    private func follow(_ url: URL) -> OpenURLAction.Result {
        let link = url.absoluteString
        guard link.hasPrefix("#") else { return .systemAction }
        let target = String(link.dropFirst())
        let chapterID = String(target.prefix { $0 != "-" })
        guard app.guide.chapter(id: chapterID) != nil else { return .discarded }
        if target != chapterID {
            nav.go(.chapter(chapterID), anchor: target)
        } else {
            nav.go(.chapter(chapterID), anchor: chapterID == chapter.id ? ReaderRow.top : nil)
        }
        return .handled
    }
}

/// Uma linha do leitor: o título de uma seção ou um bloco dela. O id é o que `nav.anchor` usa
/// para rolar: seção, âncora de título ou id do exemplo, exercício, pergunta ou laboratório.
struct ReaderRow: Identifiable {
    enum Content {
        case section(SQLCore.Section, number: String)
        case block(GuideBlock, figure: Int?)
    }

    static let top = "top"

    let id: String
    let section: String
    let content: Content

    @MainActor private static var cache: [String: [ReaderRow]] = [:]

    @MainActor
    static func rows(of chapter: Chapter) -> [ReaderRow] {
        if let hit = cache[chapter.id] { return hit }
        var rows: [ReaderRow] = []
        var figures = 0
        for (n, section) in chapter.sections.enumerated() {
            rows.append(ReaderRow(id: section.id, section: section.id, content: .section(section, number: "\(chapter.num).\(n + 1)")))
            for (i, block) in section.blocks.enumerated() {
                var figure: Int?
                if case .figure = block {
                    figures += 1
                    figure = figures
                }
                let id = anchor(of: block) ?? "\(section.id)#\(i)"
                rows.append(ReaderRow(id: id, section: section.id, content: .block(block, figure: figure)))
            }
        }
        cache[chapter.id] = rows
        return rows
    }

    private static func anchor(of block: GuideBlock) -> String? {
        switch block {
        case .heading(_, _, let anchor): anchor
        case .example(let e): e.id
        case .exercise(let e): e.id
        case .quiz(let q): q.id
        case .lab(let id, _): id
        default: nil
        }
    }

    /// A seção da primeira linha visível; com o cabeçalho do capítulo à vista, nenhuma.
    static func topSection(of visible: [String], in rows: [ReaderRow]) -> String? {
        let ids = Set(visible)
        guard !ids.contains(top) else { return nil }
        return rows.first { ids.contains($0.id) }?.section
    }
}

/// Seção à vista no capítulo aberto, para o painel destacar no roteiro.
@MainActor
@Observable
final class ReadingPosition {
    static let shared = ReadingPosition()

    private(set) var chapter: String?
    private(set) var section: String?

    func update(chapter: String, section: String?) {
        if self.chapter != chapter { self.chapter = chapter }
        if self.section != section { self.section = section }
    }

    func section(in chapter: String) -> String? {
        self.chapter == chapter ? section : nil
    }
}

private struct ChapterHeader: View {
    let chapter: Chapter
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Capítulo \(chapter.num)")
                .textCase(.uppercase)
                .font(Theme.label(11))
                .tracking(1.6)
                .foregroundStyle(color)
            Text(chapter.title)
                .font(Theme.pageTitle)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            RichTextView(blocks: BlockCache.rich(chapter.lede), size: 18, color: Theme.secondary, italic: true)
                .padding(.top, 18)
            Text(chapter.summary)
                .font(.callout)
                .foregroundStyle(Theme.secondary)
                .monospacedDigit()
                .padding(.top, 16)
            Divider().overlay(Theme.hairline).padding(.top, 18)
        }
    }
}

private struct SectionTitle: View {
    let number: String
    let title: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
            Text(title)
                .font(Theme.sectionTitle)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 28)
        .padding(.bottom, -4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Anterior e próximo na ordem de leitura (que termina nos laboratórios).
private struct ChapterFooter: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav
    let chapter: Chapter

    var body: some View {
        let sequence = app.catalog.sequence
        let index = sequence.firstIndex(of: .chapter(chapter.id))
        HStack(alignment: .top, spacing: 12) {
            if let index, index > 0 { neighbor(sequence[index - 1], next: false) }
            Spacer(minLength: 0)
            if let index, index + 1 < sequence.count { neighbor(sequence[index + 1], next: true) }
        }
    }

    private func neighbor(_ route: Route, next: Bool) -> some View {
        Button { nav.go(route) } label: {
            HStack(spacing: 12) {
                if !next { Image(systemName: "chevron.left").foregroundStyle(Theme.secondary) }
                VStack(alignment: next ? .trailing : .leading, spacing: 3) {
                    LabelText(next ? "Próximo" : "Anterior")
                    Text(app.title(of: route))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                if next { Image(systemName: "chevron.right").foregroundStyle(Theme.secondary) }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle(radius: Theme.innerRadius))
        .controlSize(.large)
    }
}

/// O painel da direita num capítulo: o roteiro, o progresso nos exercícios e o próximo capítulo.
struct ChapterInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav
    let chapter: Chapter

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                outline
                if let failure = app.db.setupFailures[chapter.id] { setupNote(failure) }
                practice
                facts
                next
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }

    private var color: Color { app.catalog.color(for: .chapter(chapter.id)) }

    private var outline: some View {
        let current = ReadingPosition.shared.section(in: chapter.id)
        return VStack(alignment: .leading, spacing: 2) {
            LabelText("Neste capítulo").padding(.bottom, 8)
            ForEach(Array(chapter.sections.enumerated()), id: \.element.id) { i, section in
                let on = section.id == current
                Button { nav.go(.chapter(chapter.id), anchor: section.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(chapter.num).\(i + 1)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(on ? color : Theme.secondary)
                            .frame(minWidth: 34, alignment: .leading)
                        Text(section.title)
                            .font(.system(size: 13, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Theme.text : Theme.prose)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .animation(.smooth(duration: 0.2), value: current)
    }

    @ViewBuilder private var practice: some View {
        let exercises = chapter.exercises
        if !exercises.isEmpty {
            let solved = exercises.filter { app.progress.progress($0.id).solved }.count
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    LabelText("Exercícios")
                    Spacer()
                    Text("\(solved) de \(exercises.count)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
                ProgressView(value: Double(solved), total: Double(exercises.count))
                    .tint(Theme.pass)
                    .padding(.bottom, 4)
                ForEach(Array(exercises.enumerated()), id: \.element.id) { i, ex in
                    let done = app.progress.progress(ex.id).solved
                    Button { nav.go(.chapter(chapter.id), anchor: ex.id) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 11))
                                .foregroundStyle(done ? Theme.pass : Theme.tertiary)
                                .accessibilityLabel(done ? "resolvido" : "por fazer")
                            Text("\(i + 1)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.secondary)
                                .frame(width: 16, alignment: .trailing)
                            Text(ex.title)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.prose)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(ex.num): \(ex.title)")
                }
            }
        }
    }

    private var facts: some View {
        let quizzes = chapter.quizzes
        let right = quizzes.filter { quiz in
            guard let key = app.progress.quizAnswer(quiz.id) else { return false }
            return quiz.options.contains { $0.key == key && $0.correct }
        }.count
        return VStack(alignment: .leading, spacing: 6) {
            LabelText("O capítulo").padding(.bottom, 2)
            fact("Exemplos executáveis", "\(chapter.exampleCount)")
            if !quizzes.isEmpty { fact("Perguntas acertadas", "\(right) de \(quizzes.count)") }
            if chapter.labCount > 0 { fact("Laboratórios", "\(chapter.labCount)") }
            fact("Esquema", app.searchPath(forChapter: chapter.id))
            fact("Leitura", app.progress.state.visitedChapters.contains(chapter.id) ? "lido" : "em andamento")
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.text)
        }
    }

    private func setupNote(_ failure: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("O setup do capítulo falhou", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.warn)
            Text("As tabelas próprias deste capítulo não foram criadas; exemplos e exercícios que dependem delas vão dar erro.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(failure)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warn.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
    }

    @ViewBuilder private var next: some View {
        let sequence = app.catalog.sequence
        if let i = sequence.firstIndex(of: .chapter(chapter.id)), i + 1 < sequence.count {
            let route = sequence[i + 1]
            VStack(alignment: .leading, spacing: 6) {
                LabelText("A seguir")
                Button(app.title(of: route)) { nav.go(route) }
                    .buttonStyle(.link)
                    .font(.system(size: 13))
            }
        }
    }
}

private extension Chapter {
    var labCount: Int {
        sections.reduce(0) { $0 + $1.blocks.filter { if case .lab = $0 { true } else { false } }.count }
    }

    /// "11 seções · 44 exemplos · 22 exercícios · 4 perguntas · 1 laboratório"
    var summary: String {
        func count(_ n: Int, _ one: String, _ many: String) -> String? {
            n == 0 ? nil : "\(n) \(n == 1 ? one : many)"
        }
        return [
            count(sections.count, "seção", "seções"),
            count(exampleCount, "exemplo executável", "exemplos executáveis"),
            count(exercises.count, "exercício", "exercícios"),
            count(quizzes.count, "pergunta", "perguntas"),
            count(labCount, "laboratório", "laboratórios"),
        ].compactMap { $0 }.joined(separator: " · ")
    }
}
