import SQLCore
import SwiftUI

/// Reproduz uma gravação de laboratório (duas ou três sessões no mesmo banco).
struct LabPlayerView: View {
    let id: String
    let title: String
    let recording: LabRecording?

    /// Quantos passos já rodaram: 0 é antes do primeiro, `steps.count` é o fim.
    @State private var position = 0
    @State private var playing = false

    var body: some View {
        TitledCard {
            header
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if let recording, recording.setupError == nil, !recording.steps.isEmpty {
                    player(recording)
                } else {
                    unavailable
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            LabelText("Laboratório", color: Catalog.lab)
            Text(title)
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
            Spacer(minLength: 8)
            if let recording, recording.setupError == nil {
                Pill(text: "\(recording.sessions.count) sessões · \(recording.steps.count) passos", color: Theme.secondary, symbol: "record.circle")
            }
        }
    }

    private var unavailable: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.warn)
            VStack(alignment: .leading, spacing: 4) {
                if let error = recording?.setupError {
                    Text("A gravação deste laboratório falhou ao preparar o cenário.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Text(error)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                } else {
                    Text("Este laboratório ainda não foi gravado.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                }
            }
        }
    }

    private func player(_ rec: LabRecording) -> some View {
        let count = rec.steps.count
        let current = position - 1
        return VStack(alignment: .leading, spacing: 14) {
            Text("Gravado \(rec.server.map { "em PostgreSQL \($0)" } ?? "num PostgreSQL real") com \(rec.sessions.count) sessões simultâneas. Avance passo a passo: cada comando roda na sessão da sua coluna.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            controls(count: count)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: LabTimeline.gap) {
                    Color.clear.frame(width: LabTimeline.badgeWidth, height: 1)
                    ForEach(rec.sessions, id: \.self) { s in
                        LabelText("Sessão \(s)", color: LabTimeline.color(of: s))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                ForEach(Array(rec.steps.enumerated()), id: \.offset) { i, step in
                    LabStepRow(index: i, step: step, recording: rec, current: current)
                }
            }
            .animation(.smooth, value: position)
        }
        .task(id: playing) {
            guard playing else { return }
            if position >= count { position = 0 }
            while !Task.isCancelled {
                position += 1
                if position >= count { break }
                try? await Task.sleep(for: .seconds(1.4))
            }
            if !Task.isCancelled { playing = false }
        }
    }

    private func controls(count: Int) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Button { go(to: 0) } label: { Label("Voltar ao início", systemImage: "backward.end.fill") }
                    .help("Voltar ao início")
                    .disabled(position == 0)
                Button { go(to: position - 1) } label: { Label("Passo anterior", systemImage: "backward.frame.fill") }
                    .help("Passo anterior")
                    .disabled(position == 0)
                Button { playing.toggle() } label: {
                    Label(playing ? "Pausar" : "Reproduzir", systemImage: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 15))
                        .frame(width: 22)
                }
                .help(playing ? "Pausar" : (position == 0 ? "Começar" : "Continuar"))
                Button { go(to: position + 1) } label: { Label("Próximo passo", systemImage: "forward.frame.fill") }
                    .help("Próximo passo")
                    .disabled(position >= count)
                Button { go(to: count) } label: { Label("Mostrar tudo", systemImage: "forward.end.fill") }
                    .help("Mostrar tudo")
                    .disabled(position >= count)
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            Slider(
                value: Binding(get: { Double(position) }, set: { go(to: Int($0.rounded())) }),
                in: 0...Double(count),
                step: 1
            )
            .accessibilityLabel("Passo da gravação")
            Text(position == 0 ? "\(count) passos" : "t\(position) de t\(count)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.secondary)
                .frame(minWidth: 74, alignment: .trailing)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.fill, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }

    private func go(to step: Int) {
        playing = false
        position = min(max(step, 0), recording?.steps.count ?? 0)
    }
}

enum LabTimeline {
    static let badgeWidth: CGFloat = 34
    static let gap: CGFloat = 10

    /// As cores das sessões no protótipo: A azul, B lilás, C verde-água.
    static func color(of session: String) -> Color {
        switch session {
        case "A": TokenPalette.identifier
        case "B": TokenPalette.keyword
        default: TokenPalette.type
        }
    }
}
