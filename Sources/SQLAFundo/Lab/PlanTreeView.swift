import SQLCore
import SwiftUI

/// Árvore do plano (EXPLAIN ANALYZE): um nó por linha, indentado pela profundidade, com linhas
/// estimadas → reais e o tempo acumulado. Clicar num nó abre os detalhes dele. Não rola sozinha:
/// só com `maxHeight` ganha uma área de rolagem, para caber dentro de cartões.
struct PlanTreeView: View {
    let plan: Plan
    var maxHeight: CGFloat?
    var showsFooter = true

    @State private var expanded: Set<Int> = []
    @State private var hovered: Int?
    /// Em coluna estreita a barra de tempo sai e a coluna de linhas encolhe: o que não pode
    /// truncar é o nome do nó, que nos níveis fundos virava "H…".
    @State private var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let maxHeight {
                ScrollView { rows }
                    .frame(maxHeight: maxHeight)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                rows
            }
            if showsFooter {
                Divider().overlay(Theme.hairline)
                PlanStats(plan: plan)
                    .padding(.top, 12)
            }
        }
        .onChange(of: plan.nodeNames) { expanded = [] }
        .onGeometryChange(for: Bool.self) { $0.size.width < 520 } action: { compact = $0 }
    }

    private var header: some View {
        HStack(spacing: PlanColumns.spacing) {
            LabelText("Nó")
                .frame(maxWidth: .infinity, alignment: .leading)
            LabelText(compact ? "Est. → reais" : "Linhas est. → reais")
                .frame(width: PlanColumns.rows(compact), alignment: .trailing)
            LabelText(compact ? "Tempo" : "Tempo acumulado")
                .frame(width: compact ? PlanColumns.time : PlanColumns.bar + PlanColumns.time + 8, alignment: .trailing)
        }
        .padding(.bottom, 7)
    }

    private var rows: some View {
        let items = plan.root.flattened
        let longest = items.compactMap(\.node.actualTime).max() ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(items, id: \.node.id) { item in
                PlanRow(
                    node: item.node,
                    depth: item.depth,
                    longest: longest,
                    compact: compact,
                    expanded: expanded.contains(item.node.id),
                    hovered: hovered == item.node.id
                )
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(expanded.contains(item.node.id) ? "Fecha os detalhes do nó" : "Abre os detalhes do nó")
                .onTapGesture {
                    withAnimation(.smooth(duration: 0.2)) {
                        if expanded.contains(item.node.id) { expanded.remove(item.node.id) } else { expanded.insert(item.node.id) }
                    }
                }
                .onHover { inside in
                    if inside { hovered = item.node.id } else if hovered == item.node.id { hovered = nil }
                }
            }
        }
    }
}

private enum PlanColumns {
    static let spacing: CGFloat = 14
    static func rows(_ compact: Bool) -> CGFloat { compact ? 96 : 146 }
    static let bar: CGFloat = 84
    static let time: CGFloat = 58
    static let indent: CGFloat = 14
}

private struct PlanRow: View {
    let node: PlanNode
    let depth: Int
    let longest: Double
    let compact: Bool
    let expanded: Bool
    let hovered: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(Theme.hairline)
            HStack(spacing: PlanColumns.spacing) {
                name
                    .frame(maxWidth: .infinity, alignment: .leading)
                rowCounts
                    .frame(width: PlanColumns.rows(compact), alignment: .trailing)
                HStack(spacing: 8) {
                    if !compact {
                        TimeBar(total: fraction(node.actualTime), exclusive: hovered || expanded ? fraction(node.exclusiveTime) : nil, color: color)
                            .frame(width: PlanColumns.bar, height: 5)
                    }
                    Text(node.actualTime.map(Numbers.ms) ?? "—")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .frame(width: PlanColumns.time, alignment: .trailing)
                }
            }
            .frame(height: 27)
            .padding(.horizontal, 6)
            .background(hovered ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
            .help(helpText)
            if expanded {
                PlanNodeDetails(node: node)
                    .padding(.leading, indent + 26)
                    .padding(.trailing, 6)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
    }

    private var indent: CGFloat { CGFloat(depth) * PlanColumns.indent }

    private var name: some View {
        HStack(spacing: 7) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .frame(width: 8)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(node.displayName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .layoutPriority(1)
            if let loops = node.loops, loops > 1 {
                Text("×\(Numbers.integer(Int(loops)))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                    .help("O nó rodou \(Numbers.integer(Int(loops))) vezes; linhas e tempo somam todas elas")
            }
            Text(node.subtitle)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.leading, indent)
    }

    private var rowCounts: some View {
        let estimate = node.estimatedTotalRows
        let warn = node.estimateIsOff
        return HStack(spacing: 4) {
            if node.neverExecuted {
                Text("não rodou").foregroundStyle(Theme.secondary)
            } else {
                Text(estimate.map { PlanFormat.rows($0) } ?? "—").foregroundStyle(Theme.secondary)
                Text("→").foregroundStyle(Theme.tertiary)
                Text(node.actualRows.map { PlanFormat.rows($0) } ?? "—").foregroundStyle(warn ? Theme.warn : Theme.text)
                if warn {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.warn)
                }
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .lineLimit(1)
    }

    private var color: Color { PlanFormat.color(of: node) }

    private func fraction(_ value: Double?) -> Double {
        guard let value, longest > 0 else { return 0 }
        return min(1, value / longest)
    }

    private var helpText: String {
        guard !node.neverExecuted else { return "Este nó não chegou a executar (never executed)" }
        var parts = ["\(node.exclusiveTime.map(Numbers.ms) ?? "—") só neste nó, sem os filhos"]
        if node.estimateIsOff { parts.append("estimativa errada por 10× ou mais") }
        return parts.joined(separator: " · ")
    }
}

/// Barra fina do tempo acumulado; com o nó em foco, a parte só dele fica mais forte.
private struct TimeBar: View {
    let total: Double
    let exclusive: Double?
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule()
                    .fill(color.opacity(exclusive == nil ? 0.9 : 0.35))
                    .frame(width: max(total > 0 ? 2 : 0, geo.size.width * total))
                if let exclusive {
                    Capsule()
                        .fill(color)
                        .frame(width: max(exclusive > 0 ? 2 : 0, geo.size.width * exclusive))
                }
            }
        }
    }
}

/// O que um nó mostra aberto: tempo só dele, loops, custo, buffers e as condições.
private struct PlanNodeDetails: View {
    let node: PlanNode

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
            if node.neverExecuted {
                line("execução", "não rodou (never executed)")
            } else if let exclusive = node.exclusiveTime {
                line("só neste nó", Numbers.ms(exclusive))
            }
            if let loops = node.loops, loops > 1 {
                line("loops", Numbers.integer(Int(loops)) + perLoop)
            }
            if let cost = node.totalCost {
                line("custo estimado", PlanFormat.cost(node.startupCost) + " .. " + PlanFormat.cost(cost))
            }
            if node.sharedHit != nil || node.sharedRead != nil {
                line("buffers", "\(Numbers.integer(node.sharedHit ?? 0)) hit · \(Numbers.integer(node.sharedRead ?? 0)) read")
            }
            ForEach(Array(node.details.enumerated()), id: \.offset) { _, d in
                line(d.label, d.value)
            }
        }
        .well()
        .textSelection(.enabled)
    }

    private var perLoop: String {
        guard let loops = node.loops, loops > 1, let est = node.estimatedRows, let real = node.actualRows else { return "" }
        return " · por loop: \(PlanFormat.rows(est)) → \(PlanFormat.rows(real / loops)) linhas"
    }

    private func line(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Rodapé: planejamento, execução, linhas devolvidas e buffers.
struct PlanStats: View {
    let plan: Plan

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            stat("Planejamento", plan.planningTime.map(Numbers.ms) ?? "—")
            separator
            stat("Execução", plan.executionTime.map(Numbers.ms) ?? "—")
            separator
            stat("Linhas", plan.root.actualRows.map { PlanFormat.rows($0) } ?? "—")
            separator
            stat("Buffers", "\(Numbers.integer(plan.totalSharedHit)) hit · \(Numbers.integer(plan.totalSharedRead)) read")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var separator: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabelText(title)
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
        }
    }
}

enum PlanFormat {
    static func rows(_ value: Double) -> String {
        Numbers.integer(Int(value.rounded()))
    }

    static func cost(_ value: Double?) -> String {
        guard let value else { return "?" }
        return value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "pt_BR")))
    }

    /// Scans em verde-água, joins em lilás, o que ordena, agrupa ou guarda em laranja, o resto em azul.
    static func color(of node: PlanNode) -> Color {
        let type = node.nodeType
        if type.contains("Scan") { return TokenPalette.type }
        if type.contains("Join") || type == "Nested Loop" { return TokenPalette.keyword }
        if ["Sort", "Incremental Sort", "Aggregate", "Hash", "Group", "WindowAgg", "Unique", "Materialize", "Memoize", "SetOp"].contains(type) {
            return TokenPalette.number
        }
        return TokenPalette.identifier
    }
}

extension PlanNode {
    /// Linhas estimadas somando todos os loops, na mesma base de `actualRows`.
    var estimatedTotalRows: Double? {
        estimatedRows.map { $0 * max(1, loops ?? 1) }
    }

    /// Loops 0 é o "never executed" do EXPLAIN ANALYZE.
    var neverExecuted: Bool { loops == 0 }

    /// Quanto a estimativa errou, como fator (≥ 1).
    var estimateError: Double? {
        guard !neverExecuted, let est = estimatedTotalRows, let real = actualRows else { return nil }
        let a = max(est, 1), b = max(real, 1)
        return max(a, b) / min(a, b)
    }

    var estimateIsOff: Bool { (estimateError ?? 1) >= 10 }
}
