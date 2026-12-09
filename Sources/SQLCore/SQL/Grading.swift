import Foundation

/// O resultado de um teste de exercício do playground.
public struct TestOutcome: Hashable, Sendable {
    public enum Why: String, Sendable { case empty, stmts, setup, error, rows, verify, probe, plan, timeout }

    public let index: Int
    public var passed = false
    public var why: Why?
    public var reason = ""
    public var ms: Double = 0
    public var error: PGError?
    /// Onde começa, no código do usuário, o comando que falhou.
    public var errorStart: Int?
    public var got: PGResult?
    public var gotTotal = 0
    public var expected: PGResult?
    public var comparison: RowComparison?
    public var probeCode: String?
    public var probeMessage: String?
    public var plan: Plan?
    public var droppedTx = 0
    public var statementCount = 0
}

public enum PlaygroundGrader {
    static let display = 120

    /// Roda um teste sobre o código do usuário. Tudo acontece dentro de BEGIN … ROLLBACK, e o
    /// esperado sai da solução de referência rodada no mesmo cenário, no mesmo banco.
    public static func run(_ c: PGConnection, exercise ex: Exercise, testIndex: Int, code: String) throws -> TestOutcome {
        let t = ex.tests[testIndex]
        let t0 = nowMs()
        var res = TestOutcome(index: testIndex)
        let all = SQLText.split(code)
        let stmts = all.filter { !SQLText.isTxControl($0.text) }
        res.droppedTx = all.count - stmts.count
        res.statementCount = stmts.count
        guard !stmts.isEmpty else {
            res.why = .empty
            res.reason = "O editor está vazio (só comentários)."
            res.ms = nowMs() - t0
            return res
        }
        if t.check == .stmts {
            let max = t.max ?? 1
            if stmts.count <= max { res.passed = true }
            else {
                res.why = .stmts
                res.reason = "Seu código tem \(stmts.count) comandos; o exercício pede \(max == 1 ? "um só" : "no máximo \(max)")."
            }
            res.ms = nowMs() - t0
            return res
        }

        var expected: PGResult?
        if t.check == .rows || t.check == .state {
            let sol = try scenario(c, ex, t) { () -> PGResult? in
                var last: PGResult?
                for s in SQLText.split(ex.solution) where !SQLText.isTxControl(s.text) {
                    let r = try c.execNow(s.text).result
                    if r.hasRows { last = r }
                }
                if t.check == .state, let verify = t.verify { return try c.execNow(verify).result }
                return last
            }
            switch sol {
            case .failure(let message):
                res.why = .setup
                res.reason = "A preparação do cenário falhou (erro do exercício): \(message)"
                res.ms = nowMs() - t0
                return res
            case .success(let r): expected = r
            }
        }

        let outcome = try scenario(c, ex, t) { () -> TestOutcome in
            var out = res
            var last: PGResult?
            var lastQuery: String?
            try c.execNow("SET LOCAL statement_timeout = \(ex.limitMs)")
            for s in stmts {
                do {
                    let r = try c.execNow(s.text).result
                    if r.hasRows { last = r }
                    if SQLText.isQueryish(s.text) { lastQuery = s.text }
                } catch let e as PGError {
                    out.why = e.code == PGError.canceledCode ? .timeout : .error
                    out.error = e
                    out.errorStart = s.start
                    out.reason = e.code == PGError.canceledCode ? "O comando passou de \(ex.limitMs) ms e foi interrompido." : e.message
                    return out
                }
            }
            try c.execNow("SET LOCAL statement_timeout = 0")
            out.got = last.map(trimmed)
            out.gotTotal = last?.rows.count ?? 0
            switch t.check {
            case .rows:
                guard let expected else { break }
                let cmp = ResultCompare.compare(user: last, expected: expected, ordered: t.ordered, names: t.names)
                out.comparison = cmp
                out.expected = trimmed(expected)
                out.passed = cmp.ok
                if !cmp.ok { out.why = .rows; out.reason = cmp.reason }
            case .state:
                guard let expected, let verify = t.verify else { break }
                let r: PGResult
                do { r = try c.execNow(verify).result }
                catch let e as PGError {
                    out.why = .verify
                    out.reason = "A consulta de verificação falhou depois do seu código: \(e.message)"
                    return out
                }
                let cmp = ResultCompare.compare(user: r, expected: expected, ordered: t.ordered, names: false)
                out.got = trimmed(r)
                out.gotTotal = r.rows.count
                out.expected = trimmed(expected)
                out.comparison = cmp
                out.passed = cmp.ok
                if !cmp.ok { out.why = .rows; out.reason = "O estado do banco não é o esperado. " + cmp.reason }
            case .probe:
                guard let sql = t.sql, let expect = t.expect else { break }
                try c.execNow("SAVEPOINT sonda")
                var code = "ok", msg = ""
                do { try c.execNow(sql) } catch let e as PGError { code = e.code ?? "erro"; msg = e.message }
                try c.execNow("ROLLBACK TO SAVEPOINT sonda")
                out.probeCode = code
                out.probeMessage = msg
                if code == expect { out.passed = true }
                else {
                    out.why = .probe
                    out.reason = expect == "ok" ? "O comando deveria ser aceito, mas falhou: \(msg)"
                        : code == "ok" ? "O comando foi aceito, mas deveria ser recusado (\(expect))."
                        : "Foi recusado com \(code) (\(msg)); o esperado era \(expect)."
                }
            case .plan:
                let target = t.target == "$last" ? lastQuery : t.target
                guard let target else {
                    out.why = .plan
                    out.reason = "Não encontrei uma consulta no seu código para analisar o plano."
                    return out
                }
                let plan: Plan
                do {
                    let r = try c.execNow("EXPLAIN (FORMAT JSON) " + ScriptRunner.trimSemicolon(target)).result
                    guard let json = r.rows.first?.first ?? nil, let p = Plan(json: json) else {
                        out.why = .plan
                        out.reason = "Não consegui ler o plano."
                        return out
                    }
                    plan = p
                } catch let e as PGError {
                    out.why = .error
                    out.error = e
                    out.reason = "O EXPLAIN falhou: \(e.message)"
                    return out
                }
                out.plan = plan
                let hay = plan.testLines.joined(separator: "\n")
                let miss = t.has.filter { hay.range(of: $0, options: .regularExpression) == nil }
                let bad = t.not.filter { hay.range(of: $0, options: .regularExpression) != nil }
                if miss.isEmpty, bad.isEmpty { out.passed = true }
                else {
                    out.why = .plan
                    var parts: [String] = []
                    if !miss.isEmpty { parts.append("falta " + (t.hasText ?? miss.joined(separator: ", "))) }
                    if !bad.isEmpty {
                        let found = bad.map { pattern -> String in
                            let line = plan.testLines.first { $0.range(of: pattern, options: .regularExpression) != nil } ?? pattern
                            let node = shortNode(line).replacingOccurrences(of: #" on \w+$"#, with: "", options: .regularExpression)
                            if pattern.hasPrefix("\\{"), pattern.hasSuffix("\\}") {
                                return String(pattern.dropFirst(2).dropLast(2)) + " em " + node
                            }
                            return node
                        }
                        var seen = Set<String>()
                        parts.append("o plano ainda tem " + found.filter { seen.insert($0).inserted }.joined(separator: ", "))
                    }
                    out.reason = "Ainda não: " + parts.joined(separator: "; ") + "."
                }
            case .stmts:
                break
            }
            return out
        }
        switch outcome {
        case .failure(let message):
            res.why = .setup
            res.reason = "A preparação do cenário falhou (erro do exercício): \(message)"
            res.ms = nowMs() - t0
            return res
        case .success(var o):
            o.ms = nowMs() - t0
            return o
        }
    }

    enum Scenario<T> { case success(T), failure(String) }

    /// BEGIN, search_path, prep do exercício e setup do teste; o corpo; ROLLBACK sempre.
    static func scenario<T>(_ c: PGConnection, _ ex: Exercise, _ t: ExerciseTest, _ body: () throws -> T) throws -> Scenario<T> {
        try c.execNow("BEGIN")
        defer {
            _ = try? c.execNow("ROLLBACK")
            _ = try? c.execNow("DEALLOCATE ALL")
        }
        try c.execNow("SET LOCAL search_path TO \(ex.searchPath)")
        do {
            if !ex.prep.isEmpty { try ScriptRunner.execScript(c, ex.prep) }
            if !t.setup.isEmpty { try ScriptRunner.execScript(c, t.setup) }
        } catch let e as PGError {
            return .failure(e.message)
        }
        return .success(try body())
    }

    static func trimmed(_ r: PGResult) -> PGResult {
        var out = r
        if out.rows.count > display { out.rows = Array(out.rows.prefix(display)) }
        return out
    }

    static func shortNode(_ n: String) -> String {
        n.replacingOccurrences(of: #" \{[^}]+\}"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #" / [^\[]+?(?= \[| on |$)"#, with: "", options: .regularExpression)
    }
}

/// O veredito de um exercício do guia.
public struct GuideVerdict: Hashable, Sendable {
    public var ok: Bool
    public var reason: String
    public var user: ScriptRun?
    public var expected: PGResult?
    public var planNodes: [String]?
}

public enum GuideGrader {
    /// Corrige um exercício do guia, como o verificador do artefato.
    public static func check(_ c: PGConnection, _ ex: GuideExercise, code raw: String, searchPath: String) throws -> GuideVerdict {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return GuideVerdict(ok: false, reason: "Escreva sua resposta no editor antes de verificar.")
        }
        let code = ex.check == .error ? raw : SQLText.stripTxControl(raw)
        func run(_ sql: String) throws -> ScriptRun { try ScriptRunner.run(c, sql, searchPath: searchPath, timeoutMs: 20_000) }

        switch ex.check {
        case .none:
            return GuideVerdict(ok: true, reason: "Exercício aberto: compare sua resposta com a solução comentada.")
        case .error:
            let u = try run(code)
            guard let e = u.error else {
                return GuideVerdict(ok: false, reason: "Sua instrução executou sem erro. O objetivo era provocar o erro \(ex.expectError ?? "")." , user: u)
            }
            if let want = ex.expectError, e.code != want {
                return GuideVerdict(ok: false, reason: "Deu erro, mas com o código \(e.code ?? "?") (\(e.message)); o esperado era \(want).", user: u)
            }
            return GuideVerdict(ok: true, reason: "", user: u)
        case .result:
            let u = try run(code)
            if let e = u.error { return GuideVerdict(ok: false, reason: "Sua consulta gerou um erro: \(e.message)", user: u) }
            let s = try run(ex.solution)
            if let e = s.error { return GuideVerdict(ok: false, reason: "Erro na solução de referência: \(e.message)", user: u) }
            return compare(u, s, ex, prefix: "", names: ex.names)
        case .script:
            let u = try run(code + "\n;\n" + ex.verify)
            if let e = u.error {
                let inVerify = u.errorStatement.map { ex.verify.contains(String($0.sql.prefix(40))) } ?? false
                return GuideVerdict(ok: false, reason: (inVerify ? "A verificação falhou depois do seu script: " : "Seu script gerou um erro: ") + e.message, user: u)
            }
            let s = try run(ex.solution + "\n;\n" + ex.verify)
            if let e = s.error { return GuideVerdict(ok: false, reason: "Erro na solução de referência: \(e.message)", user: u) }
            return compare(u, s, ex, prefix: "O estado do banco depois do seu script não é o esperado. ", names: false)
        case .plan:
            let target = ScriptRunner.trimSemicolon(ex.target.trimmingCharacters(in: .whitespacesAndNewlines))
            let u = try run(code + "\n;\nEXPLAIN (FORMAT JSON) " + target)
            if let e = u.error { return GuideVerdict(ok: false, reason: "Seu script gerou um erro: \(e.message)", user: u) }
            guard let json = u.last?.rows.first?.first ?? nil, let plan = Plan(json: json) else {
                return GuideVerdict(ok: false, reason: "Não consegui ler o plano.", user: u)
            }
            let lines = plan.guideLines
            let hay = lines.joined(separator: "\n")
            let missing = ex.expect.filter { !hay.contains($0) }
            let forbidden = ex.forbid.filter { hay.contains($0) }
            if !missing.isEmpty || !forbidden.isEmpty {
                var parts: [String] = []
                if !missing.isEmpty { parts.append("o plano deveria conter " + missing.map { "\"\($0)\"" }.joined(separator: ", ")) }
                if !forbidden.isEmpty { parts.append("o plano não deveria conter " + forbidden.map { "\"\($0)\"" }.joined(separator: ", ")) }
                return GuideVerdict(ok: false, reason: "Ainda não: " + parts.joined(separator: " e ") + ". Plano obtido: " + plan.nodeNames.joined(separator: " → "),
                                    user: u, planNodes: plan.nodeNames)
            }
            if ex.alsoResult {
                let ur = try run(code + "\n;\n" + target)
                let sr = try run(ex.solution + "\n;\n" + target)
                if let expected = sr.last {
                    let cmp = ResultCompare.compare(user: ur.last, expected: expected, ordered: ex.ordered, names: false)
                    if !cmp.ok { return GuideVerdict(ok: false, reason: cmp.reason, user: u, planNodes: plan.nodeNames) }
                }
            }
            return GuideVerdict(ok: true, reason: "", user: u, planNodes: plan.nodeNames)
        }
    }

    private static func compare(_ u: ScriptRun, _ s: ScriptRun, _ ex: GuideExercise, prefix: String, names: Bool) -> GuideVerdict {
        guard let expected = s.last else {
            return GuideVerdict(ok: false, reason: "A solução de referência não retornou linhas (erro no exercício).", user: u)
        }
        let cmp = ResultCompare.compare(user: u.last, expected: expected, ordered: ex.ordered, names: names)
        return GuideVerdict(ok: cmp.ok, reason: cmp.ok ? "" : prefix + cmp.reason, user: u, expected: expected)
    }
}

extension Plan {
    /// Os nós no formato que os exercícios do guia procuram (sem as marcas de condição).
    public var guideLines: [String] {
        root.flattened.map { item in
            let p = item.node
            var s = p.nodeType + (p.displayName == p.nodeType ? "" : " / " + p.displayName)
            if let i = p.indexName { s += " [\(i)]" }
            if let r = p.relation { s += " on \(r)" }
            return s
        }
    }
}
