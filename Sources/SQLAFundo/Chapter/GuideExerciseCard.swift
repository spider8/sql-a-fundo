import SQLCore
import SwiftUI

/// Um exercício do guia: enunciado, editor com o rascunho salvo, Executar, Verificar, dicas e
/// solução. Executar roda na loja e desfaz ao final; Verificar corrige numa cópia dela.
struct GuideExerciseCard: View {
    @Environment(AppModel.self) private var app
    let exercise: GuideExercise
    let chapter: Chapter

    @State private var output: ScriptRun?
    @State private var verdict: GuideVerdict?
    @State private var attempt = 0
    @State private var failure: PGError?
    @State private var busy: Busy?
    @State private var marks: [LineMark] = []
    @State private var revealLine: LineReveal?
    @State private var showSolution = false
    @State private var confirmSolution = false

    private enum Busy { case running, checking }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                header
                RichTextView(html: exercise.task, size: 15)
                editor
                actions
                if hintsShown > 0 { hints }
                if let failure {
                    ErrorBox(error: failure)
                } else if let output {
                    RunOutputView(run: output, expectError: exercise.check == .error ? exercise.expectError : nil, maxHeight: 260)
                }
                if let verdict {
                    GuideVerdictBanner(verdict: verdict, exercise: exercise).id(attempt)
                }
                if showSolution || verdict?.ok == true { reveal }
            }
        }
        .animation(.smooth, value: hintsShown)
        .animation(.smooth, value: showSolution)
        .animation(.smooth, value: attempt)
        .confirmationDialog("Ver a solução antes de resolver?", isPresented: $confirmSolution) {
            Button("Ver a solução") { openSolution() }
            Button("Continuar tentando", role: .cancel) {}
        } message: {
            Text(exercise.hints.isEmpty ? "Ela continua aqui depois." : "Ela continua aqui depois. Uma dica costuma bastar para destravar.")
        }
    }

    private var progress: ExerciseProgress { app.progress.progress(exercise.id) }
    private var code: String { progress.code ?? exercise.starter }
    private var hintsShown: Int { min(progress.hintsShown, exercise.hints.count) }

    private var codeBinding: Binding<String> {
        Binding(get: { code }, set: { setCode($0) })
    }

    private func setCode(_ new: String) {
        guard new != code else { return }
        app.progress.update(exercise.id) { $0.code = new == exercise.starter ? nil : new }
        marks = []
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            LabelText(exercise.num, color: Catalog.color(ofPart: chapter.part))
            Text(exercise.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            if progress.solved {
                Pill(text: "resolvido", color: Theme.pass, symbol: "checkmark")
            } else if progress.sawSolution {
                Pill(text: "solução vista", color: Theme.secondary, symbol: "eye")
            }
            if exercise.check == .none {
                Pill(text: "sem correção automática", color: Theme.secondary)
            }
            LevelDots(level: exercise.level, color: Catalog.color(ofPart: chapter.part))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 3 }
        }
    }

    private var editor: some View {
        let lines = code.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        return CodeEditor(text: codeBinding, marks: marks, revealLine: revealLine, onRun: primaryAction)
            .frame(height: CGFloat(min(max(lines + 1, 4), 18)) * 16 + 20)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.hairline))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            ActionBar {
                if busy == .running {
                    Button { app.db.cancelRunning() } label: { Label("Parar", systemImage: "stop.fill") }
                        .buttonStyle(.glass)
                } else {
                    Button(action: execute) { Label("Executar", systemImage: "play.fill") }
                        .buttonStyle(.glass)
                        .help("Só executa, sem corrigir; tudo é desfeito ao final")
                        .disabled(busy != nil || !app.db.isReady)
                }
                if exercise.check == .none {
                    Button(action: markDone) { Label("Marcar como feito", systemImage: "checkmark") }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.accent)
                        .disabled(progress.solved)
                } else {
                    Button(action: check) {
                        HStack(spacing: 6) {
                            Label("Verificar", systemImage: "checkmark")
                            KeyHint(keys: "⌘↩")
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .help("Corrigir a resposta (⌘↩ no editor)")
                    .disabled(busy != nil || !app.db.isReady)
                }
            }
            if busy != nil { ProgressView().controlSize(.small) }
            Spacer(minLength: 8)
            ActionBar {
                Button(action: showNextHint) {
                    Label(exercise.hints.isEmpty ? "Sem dicas" : "Dica \(hintsShown)/\(exercise.hints.count)", systemImage: "lightbulb")
                        .monospacedDigit()
                }
                .disabled(hintsShown >= exercise.hints.count)
                Button {
                    if showSolution {
                        showSolution = false
                    } else if progress.solved || progress.sawSolution {
                        openSolution()
                    } else {
                        confirmSolution = true
                    }
                } label: {
                    Label(solutionTitle, systemImage: showSolution ? "eye.slash" : "eye")
                }
                .disabled(exercise.solution.isEmpty && exercise.explain.isEmpty)
                Button(action: reset) { Label("Limpar", systemImage: "arrow.counterclockwise") }
                    .help("Voltar ao código inicial")
                    .disabled(code == exercise.starter && output == nil && verdict == nil)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.small)
    }

    private var solutionTitle: String {
        if showSolution { return "Ocultar solução" }
        return exercise.check == .none ? "Ver solução comentada" : "Ver solução"
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<hintsShown, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1).")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.warn)
                    RichTextView(html: exercise.hints[i], size: 14)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warn.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(Theme.warn.opacity(0.2)))
        .transition(.opacity)
    }

    private var reveal: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !exercise.solution.isEmpty {
                HStack {
                    LabelText("Solução de referência")
                    Spacer()
                    Button { setCode(exercise.solution) } label: {
                        Label("Copiar para o editor", systemImage: "arrow.up.doc")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Troca o seu código pela solução. ⌘Z no editor desfaz.")
                    .disabled(code == exercise.solution)
                }
                CodeBlock(code: exercise.solution)
            }
            if !exercise.explain.isEmpty {
                LabelText("Por quê").padding(.top, 4)
                BlockList(blocks: exercise.explain, chapter: chapter)
            }
        }
        .transition(.opacity)
    }

    private func primaryAction() {
        exercise.check == .none ? execute() : check()
    }

    private func execute() {
        guard busy == nil, app.db.isReady else { return }
        let source = code
        let sql = exercise.check == .error ? source : SQLText.stripTxControl(source)
        let path = app.searchPath(forChapter: chapter.id)
        busy = .running
        verdict = nil
        Task {
            defer { busy = nil }
            do {
                let run = try await app.db.run { c in
                    try ScriptRunner.run(c, sql, searchPath: path, mode: .rollback, timeoutMs: 20_000)
                }
                show(run, sql: sql, source: source)
            } catch {
                fail(error)
            }
        }
    }

    private func check() {
        guard exercise.check != .none, busy == nil, app.db.isReady else { return }
        let source = code
        let ex = exercise
        let graded = ex.check == .error ? source : SQLText.stripTxControl(source)
        let path = app.searchPath(forChapter: chapter.id)
        busy = .checking
        Task {
            defer { busy = nil }
            do {
                let v = try await app.db.grade { c in try GuideGrader.check(c, ex, code: source, searchPath: path) }
                verdict = v
                attempt += 1
                if let user = v.user { show(user, sql: graded, source: source) } else { output = nil; failure = nil }
                if v.ok { app.progress.update(ex.id) { $0.solved = true } }
            } catch {
                verdict = nil
                fail(error)
            }
        }
    }

    /// Mostra a saída e marca no editor a linha do erro, quando ele cai no código do aluno (o
    /// corretor roda a verificação depois dele, e BEGIN/COMMIT retirados mudam as posições).
    private func show(_ run: ScriptRun, sql: String, source: String) {
        output = run
        failure = nil
        guard sql.hasPrefix(source), let st = run.errorStatement, st.start < source.utf16.count,
              let mark = run.errorLine(in: source) else {
            marks = []
            return
        }
        marks = [mark]
        revealLine = LineReveal(line: mark.line)
    }

    private func fail(_ error: any Error) {
        output = nil
        marks = []
        failure = error as? PGError ?? PGError(message: error.localizedDescription)
    }

    private func showNextHint() {
        let next = hintsShown + 1
        app.progress.update(exercise.id) { $0.hintsShown = max($0.hintsShown, next) }
    }

    private func openSolution() {
        if !progress.solved { app.progress.update(exercise.id) { $0.sawSolution = true } }
        showSolution = true
    }

    private func markDone() {
        app.progress.update(exercise.id) { $0.solved = true }
        showSolution = true
    }

    private func reset() {
        setCode(exercise.starter)
        output = nil
        verdict = nil
        failure = nil
        marks = []
    }
}

/// Dificuldade de 1 a 3 em bolinhas.
private struct LevelDots: View {
    let level: Int
    var color: Color = Theme.accent

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...3, id: \.self) { k in
                Circle().fill(k <= level ? color : Theme.codeBackground).frame(width: 6, height: 6)
            }
        }
        .help("Dificuldade \(level) de 3")
        .accessibilityElement()
        .accessibilityLabel("Dificuldade \(level) de 3")
    }
}
