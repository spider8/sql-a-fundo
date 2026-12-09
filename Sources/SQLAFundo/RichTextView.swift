import SQLCore
import SwiftUI

/// Mostra os blocos de RichText com a tipografia do painel de leitura: serifa para o texto,
/// monoespaçada para código.
struct RichTextView: View {
    let blocks: [RichBlock]
    var size: CGFloat = 15
    var color: Color = Theme.prose
    /// O lide do capítulo: tudo em itálico.
    var italic = false

    init(html: String, size: CGFloat = 15, color: Color = Theme.prose) {
        blocks = RichText.parse(html)
        self.size = size
        self.color = color
    }

    init(blocks: [RichBlock], size: CGFloat = 15, color: Color = Theme.prose, italic: Bool = false) {
        self.blocks = blocks
        self.size = size
        self.color = color
        self.italic = italic
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let runs):
                    Text(Self.attributed(runs, size: size, italic: italic))
                        .foregroundStyle(color)
                        .lineSpacing(size * Theme.readingLeading)
                        .fixedSize(horizontal: false, vertical: true)
                case .heading(let runs, _):
                    Text(Self.attributed(runs, size: size + 2))
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.text)
                        .padding(.top, 6)
                case .list(let items):
                    VStack(alignment: .leading, spacing: size * 0.4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").font(.system(size: size, design: .serif)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
                                Text(Self.attributed(item, size: size))
                                    .foregroundStyle(color)
                                    .lineSpacing(size * Theme.readingLeading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case .code(let code):
                    CodeBlock(code: code)
                }
            }
        }
        .textSelection(.enabled)
    }

    static func attributed(_ runs: [RichInline], size: CGFloat, italic allItalic: Bool = false) -> AttributedString {
        var out = AttributedString()
        for run in runs {
            switch run {
            case .text(let s, let bold, let italic):
                var a = AttributedString(s)
                var font = Font.system(size: size, design: .serif)
                if bold { font = font.weight(.bold) }
                if italic || allItalic { font = font.italic() }
                a.font = font
                out += a
            case .code(let s):
                var a = AttributedString(s.replacingOccurrences(of: " ", with: "\u{00A0}"))
                a.font = .system(size: size * 0.84, design: .monospaced)
                a.backgroundColor = Theme.inlineCode
                a.foregroundColor = Theme.text
                out += a
            case .link(let s, let url):
                var a = AttributedString(s)
                a.font = allItalic ? .system(size: size, design: .serif).italic() : .system(size: size, design: .serif)
                a.link = URL(string: url)
                a.foregroundColor = Theme.link
                a.underlineStyle = .single
                out += a
            }
        }
        return out
    }
}

/// Código só para leitura. SQL ganha realce; outras linguagens (shell, texto) saem sem cor.
struct CodeBlock: View {
    let code: String
    var highlight = true
    var size: CGFloat = 12

    init(code: String, language: String = "sql", size: CGFloat = 12) {
        self.code = code
        highlight = language.isEmpty || language == "sql" || language == "plpgsql"
        self.size = size
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(highlight ? CodePalette.attributed(code, size: size) : plain)
                .textSelection(.enabled)
                .fixedSize()
                .padding(12)
        }
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.hairline))
    }

    private var plain: AttributedString {
        var a = AttributedString(code)
        a.font = .system(size: size, design: .monospaced)
        a.foregroundColor = Theme.text
        return a
    }
}
