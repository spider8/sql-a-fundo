import Foundation

/// O veredito de comparar o resultado do usuário com o esperado.
public struct RowComparison: Hashable, Sendable {
    public enum Kind: String, Sendable { case ok, none, cols, names, content, order }

    public var kind: Kind = .ok
    public var reason = ""
    /// Linhas do usuário que sobram e linhas esperadas que faltam (índices).
    public var extra: [Int] = []
    public var missing: [Int] = []
    public var firstBadRow: Int?
    /// Para cada linha que sobra e quase bate com uma esperada: as colunas que diferem.
    public var userCells: [Int: [Int]] = [:]
    public var expectedCells: [Int: [Int]] = [:]

    public var ok: Bool { kind == .ok }
}

public enum ResultCompare {
    /// Forma canônica de um valor: números por valor (10 dígitos), booleanos t/f, NULL à parte.
    public static func canon(_ v: String?) -> String {
        guard let v else { return "\u{0}NULL" }
        if v.range(of: #"^-?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$"#, options: .regularExpression) != nil, let d = Double(v), d.isFinite {
            return "n:" + format(d)
        }
        if v == "t" || v == "true" { return "b:t" }
        if v == "f" || v == "false" { return "b:f" }
        return "s:" + v
    }

    /// Como Number(num.toPrecision(10)) em JS, impresso sem zeros à toa.
    private static func format(_ d: Double) -> String {
        let rounded = Double(String(format: "%.9e", d)) ?? d
        if rounded == rounded.rounded(), abs(rounded) < 1e15 { return String(Int64(rounded)) }
        return String(rounded)
    }

    private static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    public static func compare(user: PGResult?, expected: PGResult, ordered: Bool = false, names: Bool = true) -> RowComparison {
        var out = RowComparison()
        guard let user else {
            out.kind = .none
            out.reason = "Seu código não devolveu nenhuma linha de resultado. O exercício espera uma consulta (ou um comando com RETURNING) no fim."
            return out
        }
        let en = expected.fields.map(\.name), un = user.fields.map(\.name)
        if un.count != en.count {
            out.kind = .cols
            out.reason = "Seu resultado tem \(plural(un.count, "coluna", "colunas")); o esperado são \(en.count) (\(en.joined(separator: ", ")))."
            return out
        }
        if names, let bad = en.indices.first(where: { en[$0] != un[$0] }) {
            out.kind = .names
            out.reason = "A coluna \(bad + 1) deveria se chamar \"\(en[bad])\", mas se chama \"\(un[bad])\". Use um alias com AS."
            return out
        }
        let key = { (row: [String?]) in row.map(canon).joined(separator: "\u{1}") }
        let uk = user.rows.map(key), ek = expected.rows.map(key)
        var pool: [String: [Int]] = [:]
        for (i, k) in ek.enumerated() { pool[k, default: []].append(i) }
        for (i, k) in uk.enumerated() {
            if var l = pool[k], !l.isEmpty { l.removeFirst(); pool[k] = l } else { out.extra.append(i) }
        }
        out.missing = pool.values.flatMap { $0 }.sorted()
        if !out.extra.isEmpty || !out.missing.isEmpty {
            out.kind = .content
            let pairs = pairRows(user: user, expected: expected, extra: out.extra, missing: out.missing)
            out.userCells = pairs.user
            out.expectedCells = pairs.expected
            var parts: [String] = []
            if uk.count != ek.count { parts.append("Seu resultado tem \(plural(uk.count, "linha", "linhas")); o esperado são \(ek.count).") }
            if !out.missing.isEmpty { parts.append(plural(out.missing.count, "linha esperada não aparece", "linhas esperadas não aparecem") + ".") }
            if !out.extra.isEmpty { parts.append(plural(out.extra.count, "linha sobra", "linhas sobram") + " (ou tem valores diferentes).") }
            if pairs.count > 0, !pairs.columns.isEmpty, pairs.columns.count <= 2 {
                let cn = pairs.columns.map { "\"\(en[$0])\"" }.joined(separator: " e ")
                parts.append((pairs.count == 1 ? "Uma linha quase bate: só difere " : "\(pairs.count) linhas quase batem: só diferem ")
                    + (pairs.columns.count == 1 ? "na coluna " : "nas colunas ") + cn + ".")
            }
            out.reason = parts.joined(separator: " ")
            return out
        }
        if ordered, let i = uk.indices.first(where: { uk[$0] != ek[$0] }) {
            out.kind = .order
            out.firstBadRow = i
            out.reason = "As linhas estão certas, mas a ordem não: a linha \(i + 1) deveria ser outra. Confira o ORDER BY e o desempate."
            return out
        }
        return out
    }

    /// Casa cada linha que sobra com a esperada mais parecida (pelo menos metade das células
    /// iguais) e anota quais células diferem.
    static func pairRows(user: PGResult, expected: PGResult, extra: [Int], missing: [Int]) -> (user: [Int: [Int]], expected: [Int: [Int]], count: Int, columns: [Int]) {
        let nc = expected.fields.count
        guard nc >= 2, !extra.isEmpty, !missing.isEmpty else { return ([:], [:], 0, []) }
        let E = Array(extra.prefix(150)), M = Array(missing.prefix(150))
        let cu = E.map { user.rows[$0].map(canon) }, ce = M.map { expected.rows[$0].map(canon) }
        let need = max(1, (nc + 1) / 2)
        var cand: [(score: Int, a: Int, b: Int)] = []
        for a in cu.indices {
            for b in ce.indices {
                var same = 0
                for c in 0..<nc where cu[a][c] == ce[b][c] { same += 1 }
                if same >= need, same < nc { cand.append((same * 2 + (cu[a][0] == ce[b][0] ? 1 : 0), a, b)) }
            }
        }
        cand.sort { $0.score != $1.score ? $0.score > $1.score : ($0.a != $1.a ? $0.a < $1.a : $0.b < $1.b) }
        var ua = Set<Int>(), ub = Set<Int>(), cols = Set<Int>()
        var u: [Int: [Int]] = [:], e: [Int: [Int]] = [:]
        var count = 0
        for c in cand where !ua.contains(c.a) && !ub.contains(c.b) {
            ua.insert(c.a)
            ub.insert(c.b)
            let diff = (0..<nc).filter { cu[c.a][$0] != ce[c.b][$0] }
            cols.formUnion(diff)
            u[E[c.a]] = diff
            e[M[c.b]] = diff
            count += 1
        }
        return (u, e, count, cols.sorted())
    }
}
