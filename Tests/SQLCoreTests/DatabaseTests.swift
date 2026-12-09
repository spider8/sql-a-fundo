import Foundation
import Testing
@testable import SQLCore

/// Sobe o PostgreSQL do app (o mesmo diretório de dados) e roda as soluções de referência de
/// todos os exercícios: cada uma precisa passar no próprio corretor. Lento na primeira vez,
/// quando o banco modelo é criado.
@Suite(.serialized) struct DatabaseTests {
    static let shared: StoreDatabase = {
        let info = try! DatabaseInfo.load(from: ResourceLocator.directory)
        let db = StoreDatabase(server: try! PostgresServer(), info: info)
        let failures = try! db.prepare()
        precondition(failures.isEmpty, "setups que falharam: \(failures)")
        return db
    }()

    static func searchPath(forChapter id: String) -> String {
        shared.info.setups[id] != nil ? "\(id), public" : "public"
    }

    /// Como no app: os corretores usam `loja_correcao`, e correções de plano pegam uma cópia nova.
    static func grader(fresh: Bool) throws -> PGConnection {
        if fresh { try shared.renewGradingCopy() }
        return try shared.connect("teste", database: StoreDatabase.gradingName)
    }

    @Test func runsAScriptAndAPlan() async throws {
        let c = try Self.shared.connect("teste")
        let run = try await c.perform { c in
            try ScriptRunner.tryRun(c, "SELECT ctid, id, nome FROM categorias WHERE id <= 3 ORDER BY id; UPDATE categorias SET nome = nome WHERE id = 2;")
        }
        #expect(run.error == nil)
        #expect(run.statements.count == 2)
        #expect(run.statements[0].result?.rows.count == 3)
        #expect(run.statements[1].command == "UPDATE 1")
        let plan = try await c.perform { c in try ScriptRunner.tryRun(c, "SELECT * FROM pedidos p JOIN clientes c ON c.id = p.cliente_id") }.plan
        #expect(plan?.root.flattened.contains { $0.node.nodeType.contains("Join") || $0.node.nodeType == "Nested Loop" } == true)
        #expect(plan?.executionTime != nil)
    }

    @Test func errorsCarrySQLStateAndPosition() async throws {
        let c = try Self.shared.connect("teste")
        let run = try await c.perform { c in try ScriptRunner.run(c, "SELECT 1;\nSELECT nada FROM produtos;") }
        #expect(run.error?.code == "42703")
        #expect(run.error?.position != nil)
        #expect(run.errorStatement?.start == 10)
    }

    @Test func cancelInterruptsALongQuery() async throws {
        let c = try Self.shared.connect("teste")
        async let run = c.perform { c in try ScriptRunner.run(c, "SELECT pg_sleep(30)") }
        try await Task.sleep(for: .milliseconds(300))
        c.cancel()
        #expect(try await run.error?.code == PGError.canceledCode)
    }

    @Test func playgroundSolutionsPassEveryTest() async throws {
        let book = try ExerciseBook.load(from: ResourceLocator.directory)
        var c = try Self.grader(fresh: true)
        var failures: [String] = []
        for ex in book.exercises {
            for i in ex.tests.indices {
                if ex.tests[i].check == .plan { c = try Self.grader(fresh: true) }
                let r = try await c.perform { c in try PlaygroundGrader.run(c, exercise: ex, testIndex: i, code: ex.solution) }
                if !r.passed { failures.append("\(ex.id) #\(i + 1) \(ex.tests[i].name): \(r.reason)") }
            }
        }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
    }

    @Test func playgroundStartersDoNotPass() async throws {
        let book = try ExerciseBook.load(from: ResourceLocator.directory)
        let c = try Self.grader(fresh: true)
        var solvedByStarter: [String] = []
        for ex in book.exercises {
            var all = true
            for i in ex.tests.indices {
                let r = try await c.perform { c in try PlaygroundGrader.run(c, exercise: ex, testIndex: i, code: ex.starter) }
                all = all && r.passed
            }
            if all { solvedByStarter.append(ex.id) }
        }
        #expect(solvedByStarter.isEmpty, "\(solvedByStarter)")
    }

    @Test func guideSolutionsPassTheirChecks() async throws {
        let guide = try Guide.load(from: ResourceLocator.directory)
        let checks = guide.chapters.flatMap { ch in
            ch.exercises.filter { $0.check != .none }.map { (ex: $0, searchPath: Self.searchPath(forChapter: ch.id)) }
        }
        func grade(_ c: PGConnection, _ item: (ex: GuideExercise, searchPath: String)) async throws -> String? {
            let v = try await c.perform { c in try GuideGrader.check(c, item.ex, code: item.ex.solution, searchPath: item.searchPath) }
            return v.ok ? nil : "\(item.ex.id) [\(item.ex.check.rawValue)]: \(v.reason)"
        }
        _ = try Self.grader(fresh: true)
        // Resultados não dependem de estimativas: quatro conexões dividem a mesma cópia.
        let shared = checks.filter { $0.ex.check != .plan }
        var failures = try await withThrowingTaskGroup(of: [String].self) { group in
            for lane in 0..<4 {
                group.addTask {
                    let c = try Self.grader(fresh: false)
                    var out: [String] = []
                    for item in shared.enumerated() where item.offset % 4 == lane {
                        if let f = try await grade(c, item.element) { out.append(f) }
                    }
                    return out
                }
            }
            return try await group.reduce(into: []) { $0 += $1 }
        }
        for item in checks where item.ex.check == .plan {
            if let f = try await grade(try Self.grader(fresh: true), item) { failures.append(f) }
        }
        #expect(failures.isEmpty, "\(failures.count) falhas:\n\(failures.sorted().joined(separator: "\n"))")
    }
}
