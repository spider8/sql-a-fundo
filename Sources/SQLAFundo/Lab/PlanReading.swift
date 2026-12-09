import Foundation
import SQLCore

/// O texto de leitura do plano, escrito a partir do que ele mostra: o nó mais caro pelo tempo só
/// dele, o maior erro de estimativa e o que o work_mem mudaria.
enum PlanReading {
    static func html(_ plan: Plan) -> String {
        let nodes = plan.root.flattened.map(\.node)
        var parts: [String] = []

        let hasJoin = nodes.contains { $0.nodeType.contains("Join") || $0.nodeType == "Nested Loop" }
        let rows = plan.root.actualRows.map { Int($0.rounded()) } ?? 0
        let delivered = rows == 1 ? "1 linha" : "\(Numbers.integer(rows)) linhas"
        parts.append(p(
            "Todo plano é uma árvore, e a leitura começa pelas folhas. Os scans buscam linhas nas tabelas, "
                + (hasJoin ? "os joins as combinam, " : "")
                + "e cada nó entrega o resultado ao nó acima, até o \(code(plan.root.displayName)) devolver \(delivered)."
        ))

        if let estimate = estimateParagraph(nodes) { parts.append(estimate) }

        if let skipped = nodes.first(where: \.neverExecuted) {
            parts.append(p("O \(code(skipped.displayName)) nem chegou a rodar (never executed): o nó acima dele já tinha o que precisava antes de pedir alguma linha."))
        }

        if let time = timeParagraph(nodes, plan: plan) {
            parts.append("<h3>O tempo é acumulado</h3>")
            parts.append(time)
        }

        parts.append(memoryParagraph(nodes))
        return parts.joined()
    }

    private static func estimateParagraph(_ nodes: [PlanNode]) -> String? {
        let measured = nodes.filter { $0.estimateError != nil }
        guard let worst = measured.max(by: { ($0.estimateError ?? 1) < ($1.estimateError ?? 1) }),
              let est = worst.estimatedTotalRows, let real = worst.actualRows, let factor = worst.estimateError
        else { return nil }
        let pair = "o planner estimou \(PlanFormat.rows(est)) e vieram \(PlanFormat.rows(real))"
        let suspect = "Quando esses números divergem por dez vezes ou mais, o plano inteiro fica suspeito, e o primeiro remédio costuma ser um \(code("ANALYZE"))."
        let fx = factor.formatted(.number.precision(.fractionLength(factor < 10 ? 1 : 0)).locale(Locale(identifier: "pt_BR")))
        if factor < 1.5 {
            return p("Compare as duas colunas de linhas. Até no nó em que mais errou, o \(code(worst.displayName)), \(pair): uma boa estimativa. \(suspect)")
        }
        if factor < 10 {
            return p("Compare as duas colunas de linhas. O maior desvio está no \(code(worst.displayName)): \(pair), um erro de \(fx)×, ainda tolerável. \(suspect)")
        }
        return p("Compare as duas colunas de linhas. No \(code(worst.displayName)) \(pair): um erro de \(fx)×, marcado em laranja. Tudo o que fica acima desse nó (o tipo de join, a ordem, a memória pedida) foi escolhido em cima de um número errado. O primeiro remédio costuma ser um \(code("ANALYZE")); quando as colunas são correlacionadas, \(code("CREATE STATISTICS")).")
    }

    private static func timeParagraph(_ nodes: [PlanNode], plan: Plan) -> String? {
        guard let top = nodes.max(by: { ($0.exclusiveTime ?? 0) < ($1.exclusiveTime ?? 0) }),
              let own = top.exclusiveTime, let total = top.actualTime
        else { return nil }
        let share = plan.executionTime.flatMap { $0 > 0 ? Int((own / $0 * 100).rounded()) : nil }
        let shareText = share.map { ", \($0)% da execução" } ?? ""
        let kids = top.children.compactMap(\.actualTime)
        if kids.isEmpty {
            let place = top.relation.map { " em \(code($0))" } ?? ""
            return p("Cada linha mostra o tempo do nó somado ao dos filhos. O nó mais caro, contando só o trabalho dele, é o \(code(top.displayName))\(place): \(Numbers.ms(own))\(shareText). Passe o mouse sobre um nó para ver a parte só dele na barra, ou clique para abrir os detalhes.")
        }
        let list = kids.map(Numbers.ms).joined(separator: " e ")
        let which = kids.count == 1 ? "o filho" : (kids.count == 2 ? "os dois filhos" : "os \(kids.count) filhos")
        var text = "Os \(Numbers.ms(total)) do \(code(top.displayName)) incluem os filhos. Tirando \(which) (\(list)), sobram \(Numbers.ms(own)) para o trabalho do próprio nó\(shareText): é o nó mais caro do plano"
        if top.children.contains(where: { $0.nodeType.contains("Scan") }) {
            text += ", e não o scan que parecia culpado"
        }
        return p(text + ". Passe o mouse sobre um nó para ver a parte só dele na barra, ou clique para abrir os detalhes.")
    }

    private static func memoryParagraph(_ nodes: [PlanNode]) -> String {
        for node in nodes {
            let detail = Dictionary(node.details.map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a })
            if detail["onde ordenou"] == "Disk" {
                return p("O \(code(node.displayName)) não coube no \(code("work_mem")) e ordenou em disco (\(detail["método"] ?? "external merge")). Aumente o work_mem ao lado e veja o método virar quicksort.")
            }
            if let batches = detail["lotes"].flatMap(Int.init), batches > 1 {
                return p("O \(code(node.displayName)) não coube no \(code("work_mem")) e foi dividido em \(batches) lotes, gravando o excedente em disco. Aumente o work_mem ao lado e veja os lotes voltarem a 1.")
            }
        }
        if nodes.contains(where: { ["Hash", "Sort", "Aggregate", "Incremental Sort"].contains($0.nodeType) }) {
            return p("Mexa no \(code("work_mem")) ao lado e veja quando o hash ou o sort deixa de caber na memória: com pouca, o Hash ganha lotes e o Sort vai para o disco.")
        }
        return p("Desligue um índice ou um tipo de nó ao lado: o plano é medido de novo na hora, e dá para ver o que o planner escolhe no lugar.")
    }

    private static func p(_ text: String) -> String { "<p>\(text)</p>" }

    private static func code(_ text: String) -> String { "<code>\(escape(text))</code>" }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
