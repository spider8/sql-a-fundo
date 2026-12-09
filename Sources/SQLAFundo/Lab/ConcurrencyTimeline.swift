import SQLCore
import SwiftUI

/// A linha do tempo das duas sessões, as versões da linha e o resumo (passo, xids, locks).
struct ConcurrencyTimeline: View {
    let lab: ConcurrencyLab

    var body: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    LabelText("Linha do tempo")
                    Spacer()
                    if lab.mode == .scenario { LabelText(lab.isolation.rawValue) }
                }
                HStack(spacing: 12) {
                    sessionHeader(.a)
                    Color.clear.frame(width: 34, height: 1)
                    sessionHeader(.b)
                }
                if lab.entries.isEmpty {
                    Text("Nada rodou ainda. Execute um comando em uma das sessões.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
                VStack(spacing: 8) {
                    ForEach(lab.entries) { entry in
                        HStack(alignment: .center, spacing: 12) {
                            cell(entry, .a)
                            badge(entry)
                            cell(entry, .b)
                        }
                        .opacity(entry.isPending ? 0.45 : 1)
                    }
                }
                .animation(.smooth, value: lab.entries.count)
                Divider()
                ConcurrencyVersions(lab: lab)
                Divider()
                footer
            }
        }
    }

    private func sessionHeader(_ side: ConcurrencyLab.Side) -> some View {
        HStack(spacing: 8) {
            LabelText("Sessão \(side.rawValue)" + (lab.currentXID(side).map { " · xid \($0)" } ?? ""), color: side.tint)
            Spacer(minLength: 4)
            SessionStatePill(lab: lab, side: side)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func cell(_ entry: ConcurrencyLab.Entry, _ side: ConcurrencyLab.Side) -> some View {
        if entry.side == side {
            StepCell(entry: entry, expectErrors: lab.mode == .scenario)
                .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }

    private func badge(_ entry: ConcurrencyLab.Entry) -> some View {
        let current = entry.id == lab.cursor - 1
        return Text("t\(entry.id + 1)")
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .foregroundStyle(current ? .white : Theme.secondary)
            .frame(width: 34, height: 22)
            .background(current ? Theme.accent : Theme.well, in: Capsule())
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 16) {
            stat("Passo", stepText)
            separator
            stat("xid A", lab.currentXID(.a) ?? "—")
            separator
            stat("xid B", lab.currentXID(.b) ?? "—")
            separator
            stat("Locks", lab.waitingLocks == 0 ? "nenhum em espera" : "\(lab.waitingLocks) em espera",
                 color: lab.waitingLocks == 0 ? Theme.text : Theme.warn)
            Spacer(minLength: 8)
            ConcurrencyLocksButton(lab: lab)
        }
    }

    private var stepText: String {
        if lab.mode == .free { return lab.cursor == 0 ? "—" : "t\(lab.cursor)" }
        return lab.cursor == 0 ? "pronto · \(lab.entries.count) passos" : "t\(lab.cursor) de t\(lab.entries.count)"
    }

    private var separator: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1, height: 30)
    }

    private func stat(_ label: String, _ value: String, color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabelText(label)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .contentTransition(.numericText())
        }
    }
}

/// Um comando de uma sessão na linha do tempo, com o resultado ou a espera.
private struct StepCell: View {
    let entry: ConcurrencyLab.Entry
    let expectErrors: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(CodePalette.attributed(entry.sql, size: 11.5))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let note = entry.note {
                Text(note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .done(let result) = entry.state, result.hasRows {
                ResultGrid(result: result, maxRows: 5, maxHeight: 120)
            }
            if case .failed(let error) = entry.state {
                ErrorBox(error: error, expected: expectErrors && Self.expectedCodes.contains(error.code ?? ""))
            }
            if let status {
                HStack {
                    Spacer()
                    status
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous)
                .strokeBorder(entry.isWaiting ? Theme.warn : Theme.hairline, lineWidth: entry.isWaiting ? 1.2 : 1)
        )
        .animation(.smooth, value: entry.isWaiting)
    }

    private static let expectedCodes: Set<String> = ["40001", "40P01"]

    private var status: AnyView? {
        switch entry.state {
        case .pending:
            return nil
        case .running:
            return AnyView(HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("executando…").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
            })
        case .waiting:
            return AnyView(Pill(text: "aguardando lock…", color: Theme.warn, symbol: "lock.fill"))
        case .done(let result):
            let wasCommit = SQLText.leadingWords(entry.sql, count: 1).hasPrefix("COMMIT")
            if wasCommit, result.command == "ROLLBACK" {
                return AnyView(Pill(text: "ROLLBACK · a transação já tinha falhado", color: Theme.warn, symbol: "arrow.uturn.backward"))
            }
            let text = (entry.waited ? "desbloqueada · " : "") + (result.command.isEmpty ? "ok" : result.command)
            return AnyView(Pill(text: text, color: Theme.pass, symbol: entry.waited ? "lock.open.fill" : nil))
        case .failed(let error):
            return AnyView(Pill(text: (entry.waited ? "desbloqueada · " : "") + "erro " + (error.code ?? ""), color: Theme.fail, symbol: "xmark"))
        }
    }
}

/// As tuplas da linha observada: cada UPDATE deixa a versão antiga e grava uma nova.
private struct ConcurrencyVersions: View {
    @Bindable var lab: ConcurrencyLab

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LabelText("Versões da linha · " + lab.watch.title)
                Spacer()
                if lab.mode == .free {
                    Stepper(value: $lab.freeRowID, in: 1...999) {
                        Text("produto \(lab.freeRowID)").font(.system(size: 11)).monospacedDigit()
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
                Text(lab.usesPageInspect ? "pageinspect" : "ctid, xmin, xmax")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
                    .help(lab.usesPageInspect
                          ? "Tuplas lidas direto das páginas da tabela, inclusive as que nenhuma sessão enxerga"
                          : "Sem pageinspect: só as versões que cada sessão e o observador enxergam")
            }
            if lab.versions.isEmpty {
                Text("As tuplas aparecem aqui depois do primeiro passo.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
                    ForEach(lab.versions) { version in
                        VersionBox(version: version, lab: lab)
                    }
                }
                .animation(.smooth, value: lab.versions)
            }
            if let note = lab.restoredNote {
                Label(note, systemImage: "arrow.uturn.backward")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct VersionBox: View {
    let version: ConcurrencyLab.Version
    let lab: ConcurrencyLab

    var body: some View {
        let (label, color) = describe()
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text("ctid \(version.ctid)").font(.system(size: 12.5, weight: .bold, design: .monospaced))
                if lab.watch.ids.count > 1 {
                    Text("id \(version.rowID)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
            Text("xmin \(version.xmin) · xmax \(version.xmax) · \(lab.watch.column) \(version.value ?? "NULL")")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .textSelection(.enabled)
            HStack(spacing: 6) {
                Pill(text: label, color: color)
                ForEach(ConcurrencyLab.Side.allCases.filter { version.seenBy.contains($0) }, id: \.self) { side in
                    Pill(text: "\(side.rawValue) vê", color: side.tint, symbol: "eye")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.hairline))
    }

    private func who(_ xid: String) -> String {
        lab.owner(ofXID: xid)?.rawValue ?? "xid \(xid)"
    }

    private func describe() -> (String, Color) {
        switch version.xminStatus {
        case "aborted": return ("descartada · ROLLBACK de \(who(version.xmin))", Theme.tertiary)
        case "in progress": return ("nova · só \(who(version.xmin)) vê, sem COMMIT", Theme.warn)
        default: break
        }
        switch (version.xmaxKind, version.xmaxStatus) {
        case ("update", "in progress"): return ("\(who(version.xmax)) está substituindo", Theme.warn)
        case ("update", "committed"): return ("morta · substituída por \(who(version.xmax))", Theme.tertiary)
        case ("lock", "in progress"): return ("travada por \(who(version.xmax))", Theme.warn)
        case ("multi", _): return ("travada por várias transações", Theme.warn)
        default: return ("versão atual", Theme.pass)
        }
    }
}
