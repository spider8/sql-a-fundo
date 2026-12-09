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

    var body: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    LabelText(number.map { "Figura \($0)" } ?? "Figura")
                    if let title {
                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let image = FigureCache.image(svg) {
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
                        .foregroundStyle(Theme.tertiary)
                }
                if let caption, !caption.isEmpty {
                    RichTextView(blocks: BlockCache.rich(caption), size: 13, color: Theme.secondary)
                }
            }
        }
    }
}

@MainActor
private enum FigureCache {
    private static var images: [String: NSImage?] = [:]

    static func image(_ svg: String) -> NSImage? {
        if let hit = images[svg] { return hit }
        let image = NSImage(data: Data(svg.utf8))
        images[svg] = image
        return image
    }
}
