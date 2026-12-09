import AppKit
import SwiftUI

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
}

/// Cores e tipos tirados do protótipo "Parsers e SQL — apps nativos de macOS".
enum Theme {
    static let text = Color(hex: 0xECECEE)
    static let prose = Color(hex: 0xE4E4E6)
    static let secondary = Color(hex: 0x98989D)
    static let tertiary = Color(hex: 0x6E6E73)
    static let link = Color(hex: 0x6AA5FF)
    /// Tinta dos botões principais (`.buttonStyle(.glassProminent).tint(Theme.accent)`).
    static let accent = Color(hex: 0x3567E0)
    static let codeBackground = Color(hex: 0x2E2E30)
    static let panel = Color(hex: 0x232325)
    static let panelRaised = Color(hex: 0x2A2A2D)
    /// Fundo das caixas de resultado dentro de um cartão.
    static let well = Color(hex: 0x1C1C1E)
    /// Raio dos cartões, como no app de referência; caixas dentro deles usam `innerRadius`, para
    /// os cantos ficarem concêntricos com o padding de 4 a 16 pt.
    static let cardRadius: CGFloat = 14
    static let innerRadius: CGFloat = 10
    /// Fundo de trechos e caixas que podem cair no painel translúcido: cor fixa vira um bloco
    /// escuro sobre o vidro, branco com opacidade funciona nos dois fundos.
    static let fill = Color.white.opacity(0.05)
    /// Fundo de `código` no meio do texto, pelo mesmo motivo.
    static let inlineCode = Color.white.opacity(0.09)
    /// Linha escolhida numa lista dentro do painel, no cinza neutro da barra lateral.
    static let selection = Color.white.opacity(0.09)
    static let hairline = Color.white.opacity(0.08)
    static let pass = Color(hex: 0x5BC98A)
    static let fail = Color(hex: 0xF0716B)
    static let warn = Color(hex: 0xF2B15C)

    /// Títulos na fonte do sistema, como no app de referência; a serifa fica para o texto corrido.
    static let pageTitle = Font.system(size: 32, weight: .bold)
    static let sectionTitle = Font.system(size: 21, weight: .bold)
    static let subheading = Font.system(size: 16, weight: .semibold)
    /// Título das telas de trabalho (exercício, laboratórios), mais denso que o de página.
    static let screenTitle = Font.system(size: 22, weight: .bold)

    /// Coluna de leitura (~70 caracteres na serifa de 16 pt) e largura da página, onde cartões,
    /// figuras e tabelas saem da coluna para os dois lados.
    static let measure: CGFloat = 640
    static let pageWidth: CGFloat = 820

    static let serif = Font.system(size: 15, design: .serif)
    static let mono = Font.system(size: 12, design: .monospaced)

    /// Rótulo em caixa alta e monoespaçado ("RESULTADO", "PLANO").
    static func label(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .semibold, design: .monospaced)
    }
}

/// Cores de realce do SQL, as mesmas fichas do protótipo.
enum TokenPalette {
    static let number = Color(hex: 0xF2B15C)
    static let op = Color(hex: 0xF681B4)
    static let identifier = Color(hex: 0x86AEFF)
    static let punctuation = Color(hex: 0xA9B2C4)
    static let type = Color(hex: 0x58D3C4)
    static let keyword = Color(hex: 0xBEA4FF)
    static let string = Color(hex: 0x8FD49A)
}

struct LabelText: View {
    let text: String
    var color: Color = Theme.secondary

    init(_ text: String, color: Color = Theme.secondary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.label())
            .tracking(1.2)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Superfície de conteúdo (exemplo, exercício, resultado). No Liquid Glass o vidro fica para a
/// camada de controles; o conteúdo usa superfícies opacas discretas, com cantos concêntricos.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panelRaised.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline))
    }
}

/// Pílula de estado ("desfeito ao final", "PRONTO") em vidro tingido.
struct Pill: View {
    let text: String
    var color: Color = Theme.secondary
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text)
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .frame(height: 20)
        .glassEffect(.regular.tint(color.opacity(0.18)), in: .capsule)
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
                    .fixedSize(horizontal: false, vertical: true)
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
            .font(.system(size: 11, weight: .regular))
            .opacity(0.7)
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
