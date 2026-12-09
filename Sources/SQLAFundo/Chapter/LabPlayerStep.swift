import SQLCore
import SwiftUI

/// Uma linha da gravação: o passo tN, o SQL na coluna da sessão que o rodou, o que aconteceu
/// (resultado, erro ou espera por lock) e a nota. Passos que ainda não rodaram ficam apagados.
struct LabStepRow: View {
    let index: Int
    let step: LabRecording.Step
    let recording: LabRecording
    /// Índice do passo atual; -1 antes de começar.
    let current: Int

    private var revealed: Bool { index <= current }
    private var isCurrent: Bool { index == current }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: LabTimeline.gap) {
                badge
                ForEach(recording.sessions, id: \.self) { s in
                    if s == step.s {
                        cell
                    } else {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
            if revealed, !step.note.isEmpty {
                Text(step.note)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isCurrent ? Theme.prose : Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, LabTimeline.badgeWidth + LabTimeline.gap)
            }
            if isCurrent { observed.padding(.leading, LabTimeline.badgeWidth + LabTimeline.gap) }
        }
        .opacity(revealed ? 1 : 0.35)
    }

    private var badge: some View {
        Text("t\(index + 1)")
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .foregroundStyle(isCurrent ? Color.white : (revealed ? Theme.text : Theme.secondary))
            .frame(width: LabTimeline.badgeWidth, height: 22)
            .background(isCurrent ? Theme.accent : Theme.codeBackground, in: Capsule())
            .padding(.top, 6)
    }

    private var cell: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(CodePalette.attributed(step.sql, size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if revealed { outcome }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous)
                .strokeBorder(isCurrent ? LabTimeline.color(of: step.s).opacity(0.6) : Theme.hairline)
        )
    }

    /// Bloqueado até o passo `completedAfter` (sem ele, até o fim da gravação).
    private var blockedNow: Bool {
        guard step.wasBlocked == true else { return false }
        return step.completedAfter.map { current < $0 } ?? true
    }

    @ViewBuilder private var outcome: some View {
        if blockedNow {
            let on = recording.steps[current].waiting.first { $0.who == step.s }?.on ?? []
            Pill(text: on.isEmpty ? "aguardando lock…" : "aguardando lock de \(on.joined(separator: ", "))…", color: Theme.warn, symbol: "lock.fill")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if step.wasBlocked == true, let after = step.completedAfter {
                    Pill(text: "desbloqueada em t\(after + 1)", color: Theme.link, symbol: "lock.open.fill")
                }
                if step.status == "error" {
                    ErrorBox(error: step.pgError)
                } else if let result = step.result, !result.fields.isEmpty {
                    ResultGrid(result: result, maxRows: 12, maxHeight: 200)
                } else {
                    Pill(text: step.command ?? "ok", color: Theme.pass, symbol: "checkmark")
                }
            }
        }
    }

    /// O estado já gravado (COMMIT) que uma terceira conexão vê depois deste passo, e quem espera quem.
    @ViewBuilder private var observed: some View {
        let waits = step.waiting
        if step.observe?.fields.isEmpty == false || !waits.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    LabelText("Estado commitado visto por uma terceira conexão", color: Theme.tertiary)
                    Spacer(minLength: 0)
                    ForEach(waits, id: \.who) { w in
                        Pill(text: "\(w.who) espera \(w.on.joined(separator: ", "))", color: Theme.warn, symbol: "hourglass")
                    }
                }
                if let o = step.observe, !o.fields.isEmpty {
                    ResultGrid(result: PGResult(fields: o.fields, rows: o.rows, command: o.command ?? ""), maxRows: 20, maxHeight: 220)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.hairline))
            .transition(.opacity)
        }
    }
}

extension LabRecording.Step {
    /// Sessões esperando por lock logo depois deste passo ("B espera A").
    fileprivate var waiting: [(who: String, on: [String])] {
        (waits ?? []).compactMap { w in
            guard let who = w["who"]?.string else { return nil }
            let on = w["on"]?.array?.compactMap(\.string) ?? []
            return on.isEmpty ? nil : (who, on)
        }
    }

    fileprivate var pgError: PGError {
        PGError(
            code: error?["code"]?.string,
            message: error?.string ?? error?["message"]?.string ?? "erro",
            detail: error?["detail"]?.string,
            hint: error?["hint"]?.string
        )
    }
}
