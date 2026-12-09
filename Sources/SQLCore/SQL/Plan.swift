import Foundation

/// Um nó de um EXPLAIN (FORMAT JSON).
public struct PlanNode: Hashable, Sendable, Identifiable {
    public let id: Int
    public let nodeType: String
    public let relation: String?
    public let alias: String?
    public let indexName: String?
    public let joinType: String?
    public let strategy: String?
    public let scanDirection: String?
    public let parentRelationship: String?
    public let estimatedRows: Double?
    public let actualRows: Double?
    public let loops: Double?
    public let totalCost: Double?
    public let startupCost: Double?
    /// Tempo acumulado (ms) do nó com os filhos, já multiplicado pelos loops.
    public let actualTime: Double?
    public let details: [(label: String, value: String)]
    public let sharedHit: Int?
    public let sharedRead: Int?
    public let raw: [String: JSONValue]
    public let children: [PlanNode]

    public static func == (a: PlanNode, b: PlanNode) -> Bool { a.id == b.id && a.raw == b.raw }
    public func hash(into h: inout Hasher) { h.combine(id); h.combine(raw) }

    /// O nome como o EXPLAIN em texto mostra: "Hash Anti Join", "HashAggregate", "Index Scan Backward".
    public var displayName: String {
        if let jt = joinType, jt != "Inner", nodeType.hasSuffix("Join") || nodeType == "Nested Loop" {
            return nodeType.replacingOccurrences(of: " Join", with: "") + " \(jt) Join"
        }
        if nodeType == "Aggregate", let s = strategy {
            return ["Hashed": "HashAggregate", "Sorted": "GroupAggregate", "Mixed": "MixedAggregate"][s] ?? "Aggregate"
        }
        if scanDirection == "Backward" { return nodeType + " Backward" }
        return nodeType
    }

    /// "pedidos p · idx_pedidos_criado_em", "chave: c.nome"…
    public var subtitle: String {
        var parts: [String] = []
        if let relation {
            parts.append(alias.flatMap { $0 != relation ? "\(relation) \($0)" : nil } ?? relation)
        }
        if let indexName { parts.append(indexName) }
        if parts.isEmpty, let first = details.first { parts.append(first.value) }
        return parts.joined(separator: " · ")
    }

    /// Tempo gasto só neste nó, tirando os filhos diretos.
    public var exclusiveTime: Double? {
        guard let actualTime else { return nil }
        let kids = children.compactMap(\.actualTime).reduce(0, +)
        return max(0, actualTime - kids)
    }

    public var flattened: [(node: PlanNode, depth: Int)] {
        var out: [(PlanNode, Int)] = []
        func walk(_ n: PlanNode, _ d: Int) {
            out.append((n, d))
            n.children.forEach { walk($0, d + 1) }
        }
        walk(self, 0)
        return out
    }
}

public struct Plan: Hashable, Sendable {
    public let root: PlanNode
    public let planningTime: Double?
    public let executionTime: Double?
    public let json: String

    public init?(json: String) {
        guard let data = json.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              let top = value.array?.first ?? (value["Plan"] != nil ? value : nil),
              case .object(let planObj)? = top["Plan"]
        else { return nil }
        var counter = 0
        root = Plan.node(planObj, &counter)
        planningTime = top["Planning Time"]?.number
        executionTime = top["Execution Time"]?.number
        self.json = json
    }

    private static let detailKeys: [(String, String)] = [
        ("Sort Key", "ordem"), ("Group Key", "chave"), ("Hash Cond", "hash"), ("Merge Cond", "merge"),
        ("Index Cond", "índice"), ("Recheck Cond", "recheck"), ("Join Filter", "filtro do join"), ("Filter", "filtro"),
        ("Sort Method", "método"), ("Rows Removed by Filter", "descartadas pelo filtro"), ("Heap Fetches", "leituras no heap"),
        ("Workers Launched", "workers"), ("Peak Memory Usage", "memória (kB)"), ("Batches", "lotes"), ("Hash Buckets", "buckets"),
        ("Sort Space Used", "espaço do sort (kB)"), ("Sort Space Type", "onde ordenou"), ("CTE Name", "CTE"), ("Subplan Name", "subplano"),
    ]

    private static func node(_ o: [String: JSONValue], _ counter: inout Int) -> PlanNode {
        let id = counter
        counter += 1
        func str(_ k: String) -> String? { o[k]?.string }
        func num(_ k: String) -> Double? { o[k]?.number }
        var details: [(String, String)] = []
        for (key, label) in detailKeys {
            guard let v = o[key] else { continue }
            switch v {
            case .string(let s): details.append((label, s))
            case .number(let n): details.append((label, n.rounded() == n ? String(Int(n)) : String(n)))
            case .array(let a): details.append((label, a.compactMap(\.string).joined(separator: ", ")))
            default: break
            }
        }
        let kids = (o["Plans"]?.array ?? []).compactMap { v -> PlanNode? in
            if case .object(let child) = v { return node(child, &counter) }
            return nil
        }
        let loops = num("Actual Loops")
        let total = num("Actual Total Time").map { $0 * (loops ?? 1) }
        return PlanNode(
            id: id, nodeType: str("Node Type") ?? "?", relation: str("Relation Name"), alias: str("Alias"),
            indexName: str("Index Name"), joinType: str("Join Type"), strategy: str("Strategy"),
            scanDirection: str("Scan Direction"), parentRelationship: str("Parent Relationship"),
            estimatedRows: num("Plan Rows"), actualRows: num("Actual Rows").map { $0 * (loops ?? 1) }, loops: loops,
            totalCost: num("Total Cost"), startupCost: num("Startup Cost"), actualTime: total, details: details,
            sharedHit: o["Shared Hit Blocks"]?.int, sharedRead: o["Shared Read Blocks"]?.int, raw: o, children: kids
        )
    }

    public var totalSharedHit: Int { root.flattened.compactMap { $0.node.parentRelationship == nil ? $0.node.sharedHit : nil }.first ?? root.sharedHit ?? 0 }
    public var totalSharedRead: Int { root.sharedRead ?? 0 }

    /// Os nós no formato que os testes de plano procuram: "Index Scan [idx] on tabela {Filter}".
    public var testLines: [String] {
        root.flattened.map { item in
            let p = item.node
            let alt = p.displayName == p.nodeType ? "" : " / " + p.displayName
            var s = p.nodeType + alt
            if let i = p.indexName { s += " [\(i)]" }
            if let r = p.relation { s += " on \(r)" }
            if p.raw["Index Cond"] != nil { s += " {Index Cond}" }
            if p.raw["Filter"] != nil { s += " {Filter}" }
            if p.raw["Join Filter"] != nil { s += " {Join Filter}" }
            return s
        }
    }

    /// Só o nome de cada nó, na ordem do plano.
    public var nodeNames: [String] { root.flattened.map { $0.node.displayName } }
}
