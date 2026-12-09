import SQLCore
import SwiftUI

/// O resultado de Verificar: faixa verde ou vermelha com o motivo, o plano obtido nos exercícios
/// de plano e, quando o resultado não bate, a tabela esperada sob demanda.
struct GuideVerdictBanner: View {
    let verdict: GuideVerdict
    let exercise: GuideExercise
    @State private var showExpected = false

    var body: some View {
        let color = verdict.ok ? Theme.pass : Theme.fail
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: verdict.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 6) {
                    if verdict.ok {
                        Text("Correto.").font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
                    }
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if exercise.check == .plan, let nodes = verdict.planNodes, !nodes.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            LabelText(verdict.ok ? "Plano" : "Plano obtido", color: Theme.tertiary)
                            Text(nodes.joined(separator: " → "))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    if canShowExpected {
                        Button(showExpected ? "Ocultar resultado esperado" : "Ver resultado esperado") {
                            showExpected.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 12.5))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(color.opacity(0.16)), in: .rect(cornerRadius: Theme.innerRadius, style: .continuous))

            if showExpected, canShowExpected, let expected = verdict.expected {
                VStack(alignment: .leading, spacing: 6) {
                    LabelText(expected.rows.count == 1 ? "Resultado esperado · 1 linha" : "Resultado esperado · \(Numbers.integer(expected.rows.count)) linhas")
                    ResultGrid(result: expected, maxRows: 50, maxHeight: 260)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                .transition(.opacity)
            }
        }
        .animation(.smooth, value: showExpected)
    }

    private var canShowExpected: Bool {
        !verdict.ok && exercise.check != .plan && verdict.expected != nil
    }

    private var message: String {
        if verdict.ok {
            switch exercise.check {
            case .error: return "O PostgreSQL recusou com o erro esperado" + (exercise.expectError.map { " (\($0))." } ?? ".")
            case .plan: return "O plano tem o que o exercício pede."
            case .script: return "O banco ficou no estado esperado."
            case .result: return "O resultado é igual ao da solução."
            case .none: return verdict.reason
            }
        }
        guard !verdict.reason.isEmpty else { return "Ainda não." }
        // Nos exercícios de plano o motivo termina com o plano obtido, que já aparece logo abaixo.
        if exercise.check == .plan, let cut = verdict.reason.range(of: " Plano obtido: ") {
            return String(verdict.reason[..<cut.lowerBound])
        }
        return verdict.reason
    }
}
