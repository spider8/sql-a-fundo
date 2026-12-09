import SQLCore
import SwiftUI

/// Pergunta de múltipla escolha. A escolha fica salva; depois dela a certa fica verde, a errada
/// vermelha e aparece a explicação.
struct QuizCard: View {
    @Environment(AppModel.self) private var app
    let quiz: GuideQuiz
    /// "Responder de novo" esconde a resposta salva até a próxima escolha, que a substitui.
    @State private var retrying = false

    var body: some View {
        let answer = retrying ? nil : app.progress.quizAnswer(quiz.id)
        let right = answer.map { key in quiz.options.contains { $0.key == key && $0.correct } }
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    LabelText(quiz.label.isEmpty ? "Pergunta" : quiz.label, color: Theme.link)
                    Spacer()
                    if let right {
                        Pill(text: right ? "acertou" : "errou", color: right ? Theme.pass : Theme.fail, symbol: right ? "checkmark" : "xmark")
                    }
                }
                RichTextView(html: quiz.question, size: 15)
                VStack(spacing: 6) {
                    ForEach(quiz.options, id: \.key) { option in
                        if let answer {
                            QuizOptionResult(option: option, picked: option.key == answer)
                        } else {
                            Button { choose(option) } label: { QuizOptionLabel(option: option) }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.roundedRectangle(radius: Theme.innerRadius))
                        }
                    }
                }
                if answer != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        if !quiz.why.isEmpty {
                            LabelText("Por quê")
                            RichTextView(html: quiz.why, size: 14)
                        }
                        Button { retrying = true } label: { Label("Responder de novo", systemImage: "arrow.counterclockwise") }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                    .transition(.opacity)
                }
            }
        }
        .animation(.smooth, value: answer)
    }

    private func choose(_ option: GuideQuiz.Option) {
        app.progress.answerQuiz(quiz.id, option.key)
        retrying = false
    }
}

private struct QuizOptionLabel: View {
    let option: GuideQuiz.Option

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(option.key)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .frame(width: 14)
            Text(quizInline(option.html, size: 14))
                .foregroundStyle(Theme.prose)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .padding(.horizontal, 2)
        .contentShape(.rect)
    }
}

/// Alternativa depois da resposta: verde a certa, vermelha a escolhida errada, as outras apagadas.
private struct QuizOptionResult: View {
    let option: GuideQuiz.Option
    let picked: Bool

    var body: some View {
        let color: Color? = option.correct ? Theme.pass : (picked ? Theme.fail : nil)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Group {
                if let color {
                    Image(systemName: option.correct ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(color)
                } else {
                    Text(option.key).foregroundStyle(Theme.secondary)
                }
            }
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .frame(width: 14)
            Text(quizInline(option.html, size: 14))
                .foregroundStyle(color == nil ? Theme.secondary : Theme.prose)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if picked {
                Text("sua resposta").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((color ?? .clear).opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous)
                .strokeBorder(color.map { $0.opacity(0.45) } ?? Theme.hairline)
        )
        .accessibilityElement(children: .combine)
        .accessibilityValue(option.correct ? "correta" : (picked ? "sua resposta, errada" : ""))
    }
}

/// O HTML curto das alternativas (negrito, código) numa linha de texto.
@MainActor private func quizInline(_ html: String, size: CGFloat) -> AttributedString {
    var out = AttributedString()
    for block in RichText.parse(html) {
        guard case .paragraph(let runs) = block else { continue }
        if !out.characters.isEmpty { out += AttributedString("\n") }
        out += RichTextView.attributed(runs, size: size)
    }
    return out.characters.isEmpty ? AttributedString(RichText.plain(html)) : out
}
