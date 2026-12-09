import AppKit
import SQLCore
import SwiftUI

/// Figura estática do guia: o SVG desenhado pelo NSImage, na largura da coluna (nunca maior que o
/// tamanho original), com o rótulo em cima e a legenda embaixo.
struct FigureView: View {
    let svg: String
    var number: Int?
    var title: String?
    var caption: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TitledCard {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                LabelText(number.map { "Figura \($0)" } ?? "Figura")
                if let title {
                    Text(title)
                        .font(Theme.cardTitle)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 10)
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if let image = FigureImage.image(svg, scheme: scheme) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(image.size, contentMode: .fit)
                        .frame(maxWidth: image.size.width)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(title ?? "Figura")
                } else {
                    Text("Não foi possível desenhar esta figura.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }
                if let caption, !caption.isEmpty {
                    RichTextView(blocks: BlockCache.rich(caption), size: 13, color: Theme.secondary)
                }
            }
        }
    }
}

/// Os SVG do guia e do diagrama da loja, desenhados pelo NSImage. O extrator grava as figuras
/// com as cores do tema escuro; na aparência clara cada cor dá lugar ao seu par.
@MainActor
enum FigureImage {
    private struct Key: Hashable {
        let svg: String
        let light: Bool
    }

    private static var images: [Key: NSImage?] = [:]

    /// Fundo, texto, linhas e os quatro pares de destaque (azul, laranja, verde, vermelho) do
    /// `tools/extract.mjs`, na ordem escuro → claro.
    private static let lightPalette: [(dark: String, light: String)] = [
        ("#1B1E22", "#FFFFFF"), ("#E2E8EE", "#1D1D1F"), ("#C3CCD5", "#3C4654"), ("#8E9AA7", "#5B6675"),
        ("#3A4652", "#B4BEC9"), ("#6DB3E4", "#1F6FB5"), ("#163044", "#DCEBF8"), ("#E2A65A", "#9A5800"),
        ("#33261A", "#FBEBD3"), ("#66C18C", "#1A7A43"), ("#15301F", "#DDF2E5"), ("#EF7F7F", "#C4302B"),
        ("#3A1C1E", "#FBE1E0"),
    ]

    static func image(_ svg: String, scheme: ColorScheme) -> NSImage? {
        let key = Key(svg: svg, light: scheme == .light)
        if let hit = images[key] { return hit }
        let source = key.light ? lightPalette.reduce(svg) { $0.replacingOccurrences(of: $1.dark, with: $1.light) } : svg
        let image = NSImage(data: Data(source.utf8))
        images[key] = image
        return image
    }
}
