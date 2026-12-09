import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// Uma cor por aparência. Sem a versão de alto contraste, vale a comum.
    static func adaptive(dark: NSColor, light: NSColor, darkHC: NSColor? = nil, lightHC: NSColor? = nil) -> NSColor {
        NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.darkAqua, .aqua, .accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua]) {
            case .accessibilityHighContrastDarkAqua: darkHC ?? dark
            case .accessibilityHighContrastAqua: lightHC ?? light
            case .darkAqua: dark
            default: light
            }
        }
    }

    static func adaptive(dark: UInt32, light: UInt32, darkHC: UInt32? = nil, lightHC: UInt32? = nil) -> NSColor {
        adaptive(dark: NSColor(hex: dark), light: NSColor(hex: light),
                 darkHC: darkHC.map { NSColor(hex: $0) }, lightHC: lightHC.map { NSColor(hex: $0) })
    }

    /// Véu sobre o fundo: branco no escuro, preto no claro, mais forte com alto contraste.
    static func veil(_ alpha: CGFloat, highContrast: CGFloat) -> NSColor {
        adaptive(dark: NSColor(white: 1, alpha: alpha), light: NSColor(white: 0, alpha: alpha * 0.9),
                 darkHC: NSColor(white: 1, alpha: highContrast), lightHC: NSColor(white: 0, alpha: highContrast))
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    static func adaptive(dark: UInt32, light: UInt32, darkHC: UInt32? = nil, lightHC: UInt32? = nil) -> Color {
        Color(nsColor: .adaptive(dark: dark, light: light, darkHC: darkHC, lightHC: lightHC))
    }
}

/// Cores e tipos do SQL a fundo. Cada cor tem versão clara, escura e de alto contraste; os textos
/// passam de 4,5:1 sobre o fundo da janela e dos cartões nas duas aparências.
enum Theme {
    static let text = Color.adaptive(dark: 0xECECEE, light: 0x1D1D1F, darkHC: 0xFFFFFF, lightHC: 0x000000)
    static let prose = Color.adaptive(dark: 0xE4E4E6, light: 0x2C2C2E, darkHC: 0xFFFFFF, lightHC: 0x000000)
    static let secondary = Color.adaptive(dark: 0xB0B0B5, light: 0x636366, darkHC: 0xD1D1D6, lightHC: 0x3A3A3C)
    /// Para o que acompanha um texto principal: separadores, números de linha, marcas apagadas.
    /// Não passa de 4,5:1 sobre cartões: texto que informa algo vai em `secondary`.
    static let tertiary = Color.adaptive(dark: 0x98989D, light: 0x7A7A80, darkHC: 0xB0B0B5, lightHC: 0x545458)
    static let link = Color.adaptive(dark: 0x7DB2FF, light: 0x0058C7, darkHC: 0xA8CBFF, lightHC: 0x003F99)
    /// Tinta dos botões principais (`.buttonStyle(.glassProminent).tint(Theme.accent)`): o azul
    /// do ícone, escuro o bastante para o rótulo branco nas duas aparências.
    static let accent = Color(hex: 0x3567E0)
    /// Fundo do editor de código e da margem de números.
    static let panel = Color.adaptive(dark: 0x1A1A1C, light: 0xFFFFFF)
    /// Caixas dentro de um cartão (editor, resultado, plano): mais fundas que ele no escuro,
    /// papel branco no claro.
    static let well = Color.adaptive(dark: 0x1C1C1E, light: 0xFFFFFF, darkHC: 0x000000)
    /// Trilho opaco de barras e marcadores, por baixo da parte preenchida.
    static let track = Color.adaptive(dark: 0x38383B, light: 0xDCDCE1, darkHC: 0x4A4A4E, lightHC: 0xAEAEB2)
    /// Raio dos cartões, como no app de referência; caixas dentro deles usam `innerRadius`, para
    /// os cantos ficarem concêntricos com o padding de 4 a 16 pt.
    static let cardRadius: CGFloat = 14
    static let innerRadius: CGFloat = 10
    /// Linhas de lista com realce ao passar o mouse e etiquetas pequenas.
    static let rowRadius: CGFloat = 6
    /// Fundos que podem cair no painel translúcido: um véu, e não uma cor opaca.
    static let fill = Color(nsColor: .veil(0.05, highContrast: 0.1))
    /// Fundo de `código` no meio do texto, pelo mesmo motivo.
    static let inlineCode = Color(nsColor: .veil(0.09, highContrast: 0.16))
    /// Linha escolhida numa lista dentro do painel, no cinza neutro da barra lateral.
    static let selection = Color(nsColor: .veil(0.09, highContrast: 0.18))
    static let hover = Color(nsColor: .veil(0.06, highContrast: 0.12))
    /// Linhas alternadas das tabelas de resultado.
    static let stripe = Color(nsColor: .veil(0.03, highContrast: 0.06))
    static let hairline = Color(nsColor: .veil(0.08, highContrast: 0.35))
    static let pass = Color.adaptive(dark: 0x5BC98A, light: 0x1A7A43, darkHC: 0x7DDCA4, lightHC: 0x0F5C30)
    static let fail = Color.adaptive(dark: 0xFF847D, light: 0xC4302B, darkHC: 0xFFA19B, lightHC: 0x9E1F1A)
    static let warn = Color.adaptive(dark: 0xF2B15C, light: 0x9A5800, darkHC: 0xFFC97F, lightHC: 0x7A4500)

    /// Títulos na fonte do sistema, como no app de referência; a serifa fica para o texto corrido.
    static let pageTitle = Font.system(size: 32, weight: .bold)
    static let sectionTitle = Font.system(size: 21, weight: .bold)
    static let subheading = Font.system(size: 16, weight: .semibold)
    /// Título das telas de trabalho (exercício, laboratórios), mais denso que o de página.
    static let screenTitle = Font.system(size: 22, weight: .bold)
    /// Título de um cartão (exemplo, exercício, laboratório).
    static let cardTitle = Font.system(size: 13, weight: .semibold)

    /// Corpo do texto corrido dos capítulos, em serifa, e a entrelinha em fração do corpo.
    static let readingSize: CGFloat = 17
    static let readingLeading: CGFloat = 0.38
    /// Coluna de leitura (~70 caracteres na serifa de 17 pt) e largura da página, onde cartões,
    /// figuras e tabelas saem da coluna para os dois lados.
    static let measure: CGFloat = 600
    static let pageWidth: CGFloat = 780
    /// O menor corpo de texto do app: 10 pt é o mínimo do macOS.
    static let minimumSize: CGFloat = 10

    /// Rótulo em caixa alta e monoespaçado ("RESULTADO", "PLANO").
    static func label(_ size: CGFloat = 10) -> Font {
        .system(size: max(size, minimumSize), weight: .semibold, design: .monospaced)
    }
}

/// Cores de realce do SQL: as fichas do protótipo no escuro, e uma versão para o fundo branco.
enum TokenPalette {
    static let number = Color.adaptive(dark: 0xF2B15C, light: 0x9A5800)
    static let op = Color.adaptive(dark: 0xF681B4, light: 0xB0336B)
    static let identifier = Color.adaptive(dark: 0x86AEFF, light: 0x1F5FBF)
    static let punctuation = Color.adaptive(dark: 0xA9B2C4, light: 0x5B6478)
    static let type = Color.adaptive(dark: 0x58D3C4, light: 0x0B7A6E)
    static let keyword = Color.adaptive(dark: 0xBEA4FF, light: 0x7B3FC4)
    static let string = Color.adaptive(dark: 0x8FD49A, light: 0x2E7D32)
}

struct LabelText: View {
    let text: String
    var color: Color = Theme.secondary

    init(_ text: String, color: Color = Theme.secondary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(Theme.label())
            .tracking(1.2)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

extension View {
    /// Cartão do conteúdo: véu e fio de borda, sem vidro (o vidro fica para a camada de controles).
    func card(radius: CGFloat = Theme.cardRadius, fill: Color = Theme.fill) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(fill, in: shape).overlay(shape.strokeBorder(Theme.hairline))
    }

    /// Caixa dentro de um cartão: o editor, um resultado, um plano.
    func well(padding: CGFloat = 10) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: Theme.innerRadius, fill: Theme.well)
    }

    /// Moldura de um editor dentro de um cartão: recorte e fio, no raio das caixas internas.
    func editorFrame() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous)
        return clipShape(shape).overlay(shape.strokeBorder(Theme.hairline))
    }

    /// Faixa tingida dentro do conteúdo (dica, aviso, veredito): a cor em véu e um fio dela.
    func tinted(_ color: Color, radius: CGFloat = Theme.innerRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(color.opacity(0.1), in: shape).overlay(shape.strokeBorder(color.opacity(0.3)))
    }
}

/// Superfície de conteúdo (exemplo, exercício, resultado). No Liquid Glass o vidro fica para a
/// camada de controles; o conteúdo usa superfícies discretas, com cantos concêntricos.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }
}

/// Cartão com uma faixa de título separada do corpo por um fio: exemplo, exercício, pergunta,
/// laboratório e figura.
struct TitledCard<Header: View, Content: View>: View {
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .frame(minHeight: 42)
            Divider().overlay(Theme.hairline)
            content
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Pílula de estado ("desfeito ao final", "Resolvido"). Fica no conteúdo, então leva um
/// preenchimento tingido, e não vidro: o vidro é da camada dos controles.
struct Pill: View {
    let text: String
    var color: Color = Theme.secondary
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .frame(height: 20)
        .background(color.opacity(0.16), in: .capsule)
    }
}

/// Barra flutuante de ações (Executar, Verificar…): botões em vidro num só contêiner, para o
/// vidro se fundir quando eles ficam próximos.
struct ActionBar<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) { content }
        }
    }
}

/// Título e subtítulo das telas de trabalho, com um controle opcional à direita.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.screenTitle).foregroundStyle(Theme.text)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(3)
                    .help(subtitle)
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Atalho exibido ao lado do rótulo de um botão.
struct KeyHint: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.subheadline)
            .opacity(0.85)
    }
}

/// Estado vazio de um painel: símbolo, título, uma frase e, se houver, um botão pequeno.
struct EmptyState<Action: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(Theme.secondary)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .frame(maxWidth: 320)
            action.controlSize(.small).padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Action == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

/// Número em pt-BR: 4.112, 0,94.
enum Numbers {
    static func integer(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "pt_BR")))
    }

    static func ms(_ value: Double) -> String {
        let digits = value < 10 ? 2 : (value < 100 ? 1 : 0)
        return value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "pt_BR"))) + " ms"
    }
}

/// O vidro do painel da direita: deixa a área de trabalho aparecer por trás da janela, como as
/// barras laterais do sistema e o painel de leitura do app de referência.
struct BehindWindowMaterial: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}
