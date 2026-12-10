import Foundation
import Observation
import SQLCore

/// O estado de um exercício aberto: código, resultado dos testes e o último "Experimentar".
@MainActor
@Observable
final class ExerciseSession {
    let exercise: Exercise
    @ObservationIgnored unowned let app: AppModel

    var code: String {
        didSet {
            guard code != oldValue else { return }
            app.progress.update(exercise.id) { $0.code = code }
            scheduleAutoRun()
        }
    }

    private(set) var results: [TestOutcome?]
    /// Mensagem da regra `forbid` que o código quebrou: os testes nem rodam.
    private(set) var forbidMessage: String?
    /// Falha do banco ao corrigir (conexão caiu, servidor parado), que não é culpa do código.
    private(set) var failure: String?
    private(set) var running = false
    private(set) var finishedOnce = false
    /// Código da última correção, para apontar linhas e decidir se vale testar de novo.
    private(set) var testedCode: String?
    /// Resolvido nesta correção (para a comemoração).
    private(set) var justSolved = false

    /// Cenário do Experimentar: 0 é o banco original; k usa o setup do teste k.
    var tryScenario = 0
    var tryPlan = true
    private(set) var tryResult: ScriptRun?
    private(set) var tryCode: String?
    private(set) var tryFailure: String?
    private(set) var trying = false

    @ObservationIgnored private var suiteTask: Task<Void, Never>?
    @ObservationIgnored private var autoRun: Task<Void, Never>?
    @ObservationIgnored private var tryTask: Task<Void, Never>?

    init(exercise: Exercise, app: AppModel) {
        self.exercise = exercise
        self.app = app
        code = app.progress.progress(exercise.id).code ?? exercise.starter
        results = Array(repeating: nil, count: exercise.tests.count)
    }

    var progress: ExerciseProgress { app.progress.progress(exercise.id) }
    var total: Int { exercise.tests.count }
    var passedCount: Int { results.compactMap { $0 }.filter(\.passed).count }
    var failedCount: Int { results.compactMap { $0 }.filter { !$0.passed }.count }
    var allPassed: Bool { finishedOnce && !running && forbidMessage == nil && failure == nil && passedCount == total }

    var nextExercise: Exercise? { neighbor(1) }
    var previousExercise: Exercise? { neighbor(-1) }

    private func neighbor(_ delta: Int) -> Exercise? {
        let all = app.book.exercises
        guard let i = all.firstIndex(where: { $0.id == exercise.id }), all.indices.contains(i + delta) else { return nil }
        return all[i + delta]
    }

    func showNextHint() {
        app.progress.update(exercise.id) { $0.hintsShown = min(exercise.hints.count, $0.hintsShown + 1) }
    }

    func hideHints() {
        app.progress.update(exercise.id) { $0.hintsShown = 0 }
    }

    func noteSolutionSeen() {
        app.progress.update(exercise.id) { $0.sawSolution = true }
    }

    func dismissSolvedBanner() { justSolved = false }

    func resetToStarter() { replaceCode(exercise.starter) }
    func loadSolution() { replaceCode(exercise.solution) }

    /// Para tudo o que ainda poderia gravar no progresso depois de ele ser zerado.
    func cancelPending() {
        suiteTask?.cancel()
        autoRun?.cancel()
        tryTask?.cancel()
    }

    private func replaceCode(_ text: String) {
        code = text
        autoRun?.cancel()
    }

    /// Depois de uma correção que acertou alguma coisa, editar testa de novo sozinho, com calma.
    private func scheduleAutoRun() {
        autoRun?.cancel()
        guard finishedOnce, forbidMessage == nil, passedCount > 0 else { return }
        autoRun = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            runTests()
        }
    }

    func runTests() {
        autoRun?.cancel()
        let code = self.code
        if running, code == testedCode { return }
        guard app.db.isReady else {
            failure = "O PostgreSQL ainda está iniciando. Tente de novo em alguns segundos."
            return
        }
        suiteTask?.cancel()
        results = Array(repeating: nil, count: total)
        forbidMessage = nil
        failure = nil
        justSolved = false
        testedCode = code

        let plain = SQLText.stripComments(code)
        if let rule = exercise.forbid.first(where: { Self.matches(plain, $0.pattern) }) {
            forbidMessage = rule.message
            running = false
            finish()
            return
        }

        running = true
        let ex = exercise
        let (stream, sink) = AsyncStream.makeStream(of: TestOutcome.self)
        let db = app.db
        suiteTask = Task {
            let grading = Task { () -> String? in
                defer { sink.finish() }
                do {
                    try await db.grade { c in
                        for i in ex.tests.indices {
                            let outcome = try PlaygroundGrader.run(c, exercise: ex, testIndex: i, code: code)
                            if case .terminated = sink.yield(outcome) { return }
                        }
                    }
                    return nil
                } catch let e as PGError {
                    return e.message
                } catch {
                    return error.localizedDescription
                }
            }
            for await outcome in stream {
                guard !Task.isCancelled else { break }
                results[outcome.index] = outcome
            }
            let error = await grading.value
            guard !Task.isCancelled else { return }
            if let error { failure = "A correção parou: \(error)" }
            running = false
            finish()
        }
    }

    private func finish() {
        finishedOnce = true
        let all = allPassed
        let was = progress.solved
        let passed = forbidMessage == nil ? passedCount : 0
        app.progress.update(exercise.id) {
            $0.solved = $0.solved || all
            $0.passed = passed
            $0.total = total
        }
        justSolved = all && !was
    }

    /// O primeiro teste que parou num erro do código, com a linha onde o comando quebrou.
    var firstError: (outcome: TestOutcome, line: Int)? {
        guard let src = testedCode else { return nil }
        for r in results.compactMap({ $0 }) {
            guard r.why == .error, let e = r.error, let start = r.errorStart else { continue }
            let offset = start + max(0, (e.position ?? 1) - 1)
            return (r, SQLText.lineColumn(src, offset: offset).line)
        }
        return nil
    }

    /// Marcas no editor: o erro dos testes ou do Experimentar, enquanto o código tiver as
    /// mesmas linhas da execução que o produziu.
    var marks: [LineMark] {
        let lines = Self.lineCount(code)
        if let hit = firstError, let src = testedCode, Self.lineCount(src) == lines {
            let e = hit.outcome.error
            return [LineMark(line: hit.line, message: [e?.code, e?.message].compactMap { $0 }.joined(separator: ": "))]
        }
        if let run = tryResult, let src = tryCode, Self.lineCount(src) == lines, let mark = run.errorLine(in: src) {
            return [mark]
        }
        return []
    }

    /// Armadilhas do exercício que a última correção disparou.
    var trapsHit: [Exercise.Trap] {
        guard finishedOnce, !running, forbidMessage == nil, let src = testedCode else { return [] }
        let done = results.compactMap { $0 }
        let plain = SQLText.stripComments(src)
        return exercise.traps.filter { trap in
            if trap.on == "timeout" { return done.contains { $0.why == .timeout } }
            if trap.on.hasPrefix("code:") {
                let code = String(trap.on.dropFirst(5))
                return done.contains { $0.error?.code == code }
            }
            guard done.contains(where: { !$0.passed }) else { return false }
            return trap.pattern.map { Self.matches(plain, $0) } ?? true
        }
    }

    func runTry() {
        tryTask?.cancel()
        guard app.db.isReady else {
            tryFailure = "O PostgreSQL ainda está iniciando."
            return
        }
        let ex = exercise
        let code = self.code
        let explain = tryPlan
        let setup = exercise.tests.indices.contains(tryScenario - 1) ? exercise.tests[tryScenario - 1].setup : ""
        let db = app.db
        trying = true
        tryFailure = nil
        tryTask = Task {
            do {
                let run = try await db.run { c in
                    try ScriptRunner.tryRun(c, code, searchPath: ex.searchPath, prep: ex.prep, setup: setup,
                                            explain: explain, timeoutMs: ex.limitMs + 7000)
                }
                guard !Task.isCancelled else { return }
                tryResult = run
                tryCode = code
            } catch {
                guard !Task.isCancelled else { return }
                tryFailure = (error as? PGError)?.message ?? error.localizedDescription
            }
            trying = false
        }
    }

    func stopTry() {
        app.db.cancelRunning()
    }

    /// Roda o Experimentar no cenário de um teste.
    func openInTry(test index: Int) {
        tryScenario = exercise.tests[index].setup.isEmpty ? 0 : index + 1
        runTry()
    }

    /// Os padrões dos exercícios são regex de JavaScript com a flag `i`.
    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func lineCount(_ text: String) -> Int { text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 } }
}
