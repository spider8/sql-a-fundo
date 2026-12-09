import AppKit
import SQLCore
import SwiftUI

/// Uma lista de blocos do guia (texto, tabelas, figuras, exemplos…), na ordem em que vêm.
struct BlockList: View {
    let blocks: [GuideBlock]
    let chapter: Chapter
    var textSize: CGFloat = Theme.readingSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block, chapter: chapter, textSize: textSize)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Um bloco do guia. No capítulo cada bloco é uma linha da pilha preguiçosa; a `BlockList`
/// empilha os blocos aninhados (avisos, explicações de exercícios).
struct BlockView: View {
    @Environment(AppModel.self) private var app
    let block: GuideBlock
    let chapter: Chapter
    var textSize: CGFloat = Theme.readingSize
    /// Posição da figura no capítulo, para o rótulo "Figura 3".
    var figureNumber: Int?

    var body: some View {
        switch block {
        case .prose(let html):
            RichTextView(blocks: BlockCache.rich(html), size: textSize)
        case .heading(let level, let text, _):
            Text(text)
                .font(level <= 3 ? .system(size: 18, weight: .bold) : Theme.subheading)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, level <= 3 ? 12 : 6)
                .padding(.bottom, -6)
                .accessibilityAddTraits(.isHeader)
        case .quote(let html):
            HStack(alignment: .top, spacing: 14) {
                Capsule().fill(Theme.tertiary).frame(width: 3)
                RichTextView(blocks: BlockCache.rich(html), size: textSize - 1, color: Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 4)
        case .definitions(let items):
            DefinitionList(items: items, textSize: textSize)
        case .code(let lang, let caption, let text):
            VStack(alignment: .leading, spacing: 6) {
                let title = caption ?? lang
                if !title.isEmpty { LabelText(title) }
                CodeBlock(code: text, language: Self.highlighting(lang), size: 13)
            }
        case .table(let table):
            GuideTableView(table: table)
        case .figure(let svg, let label, let caption):
            FigureView(svg: svg, number: figureNumber, title: label, caption: caption)
        case .callout(let kind, let label, let title, let blocks):
            CalloutView(kind: kind, label: label, title: title, blocks: blocks, chapter: chapter)
        case .example(let example):
            ExampleCard(example: example, chapter: chapter)
        case .exercise(let exercise):
            GuideExerciseCard(exercise: exercise, chapter: chapter)
        case .quiz(let quiz):
            QuizCard(quiz: quiz)
        case .lab(let id, let title):
            LabPlayerView(id: id, title: title, recording: app.labs[id])
        }
    }

    private static let sqlDialects: Set<String> = [
        "sql", "psql", "plpgsql", "postgresql", "mysql", "sqlite", "oracle", "duckdb", "clickhouse", "cockroachdb",
    ]

    /// "sql (padrão)", "postgresql (produção)", "mysql 8": o primeiro termo diz se o trecho é SQL.
    /// "postgresql.conf" e "pg_hba.conf" não são.
    private static func highlighting(_ lang: String) -> String {
        let head = lang.lowercased().split { $0 == " " || $0 == "(" }.first.map(String.init) ?? ""
        return sqlDialects.contains(head) ? "sql" : "text"
    }
}

extension GuideBlock {
    /// Blocos que saem da coluna de leitura e ocupam a largura da página.
    var isWide: Bool {
        switch self {
        case .code, .table, .figure, .example, .exercise, .quiz, .lab: true
        case .prose, .heading, .quote, .definitions, .callout: false
        }
    }
}

/// HTML já lido, para o capítulo não refazer o parse a cada redesenho.
@MainActor
enum BlockCache {
    private static var rich: [String: [RichBlock]] = [:]

    static func rich(_ html: String) -> [RichBlock] {
        if let hit = rich[html] { return hit }
        let blocks = RichText.parse(html)
        rich[html] = blocks
        return blocks
    }
}

private struct DefinitionList: View {
    let items: [GuideDefinition]
    let textSize: CGFloat

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                if i > 0 { Divider().overlay(Theme.hairline) }
                GridRow {
                    Text(item.term)
                        .font(.system(size: textSize - 1, weight: .semibold, design: .serif))
                        .foregroundStyle(Theme.text)
                        .frame(width: 150, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    RichTextView(blocks: BlockCache.rich(item.html), size: textSize - 1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Tabela do guia. Até quatro colunas ela ocupa a largura do texto; mais que isso, as colunas
/// ganham largura fixa e a tabela rola de lado.
struct GuideTableView: View {
    let table: GuideTable

    private var wide: Bool { table.head.count > 4 }
    /// Cabeçalho vazio na primeira coluna: ela traz o nome de cada linha.
    private var rowHeaders: Bool { table.head.first?.isEmpty == true }

    var body: some View {
        Card(padding: 0) {
            if wide {
                ScrollView(.horizontal) { grid }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            } else {
                grid
            }
        }
    }

    private var grid: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 10) {
            GridRow {
                ForEach(Array(table.head.enumerated()), id: \.offset) { _, html in
                    Text(RichText.plain(html).uppercased())
                        .font(Theme.label())
                        .tracking(0.8)
                        .foregroundStyle(Theme.secondary)
                        .modifier(ColumnWidth(wide: wide))
                }
            }
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                Divider().overlay(Theme.hairline)
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, html in
                        Group {
                            if column == 0 && rowHeaders {
                                Text(RichText.plain(html))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                            } else {
                                RichTextView(blocks: BlockCache.rich(html), size: 13)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .modifier(ColumnWidth(wide: wide))
                    }
                }
            }
        }
        .padding(14)
    }

    private struct ColumnWidth: ViewModifier {
        let wide: Bool

        func body(content: Content) -> some View {
            if wide {
                content.frame(width: 170, alignment: .leading)
            } else {
                content.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Os quadros "Armadilha", "Mergulho", "No PostgreSQL" e "Observação".
private struct CalloutView: View {
    let kind: String
    let label: String
    let title: String
    let blocks: [GuideBlock]
    let chapter: Chapter

    var body: some View {
        let (symbol, color) = style
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                LabelText(label, color: color)
            }
            if !title.isEmpty {
                Text(title)
                    .font(Theme.subheading)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            BlockList(blocks: blocks, chapter: chapter, textSize: 15)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(color.opacity(0.22)))
    }

    private var style: (String, Color) {
        switch kind {
        case "warn": ("exclamationmark.triangle.fill", Theme.warn)
        case "deep": ("arrow.down.to.line", Catalog.internals)
        case "pg": ("cylinder.split.1x2", Catalog.lab)
        case "tip": ("lightbulb", Theme.pass)
        default: ("info.circle", Theme.secondary)
        }
    }
}
