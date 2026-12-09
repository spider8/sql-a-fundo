import SQLCore
import SwiftUI

/// A lista de testes: resumo, avisos (erro, armadilhas, tempo) e uma linha por teste que abre
/// com o motivo da falha, o obtido ao lado do esperado e o plano.
struct TestResultsView: View {
    @Environment(AppModel.self) private var app
    let session: ExerciseSession
    let onReveal: (Int) -> Void
    let onTry: (Int) -> Void
    @State private var onlyFailures = false
    @State private var expanded: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summary
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                let notices = TestNotices(session: session, onReveal: onReveal)
                if notices.hasContent {
                    notices.padding(.horizontal, 16).padding(.bottom, 12)
                }
                Divider().overlay(Theme.hairline)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visible, id: \.self) { i in
                        TestRow(
                            index: i,
                            test: session.exercise.tests[i],
                            outcome: session.results[i],
                            running: session.running,
                            testedCode: session.testedCode ?? "",
                            expanded: expanded.contains(i),
                            onToggle: { toggle(i) },
                            onReveal: onReveal,
                            onTry: { onTry(i) }
                        )
                        Divider().overlay(Theme.hairline)
                    }
                    if onlyFailures, visible.isEmpty, !session.running {
                        Text("Nenhuma falha.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                            .padding(20)
                    }
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onChange(of: session.running) { _, running in
            guard !running, expanded.isEmpty, let first = session.results.firstIndex(where: { $0?.passed == false }) else { return }
            expanded.insert(first)
        }
    }

    private var summary: some View {
        let total = session.total
        return HStack(spacing: 12) {
            ProgressView(value: Double(session.passedCount), total: Double(max(total, 1)))
                .tint(session.allPassed ? Theme.pass : Theme.warn)
                .frame(width: 140)
            Text(session.finishedOnce || session.running ? "\(session.passedCount) de \(total) testes passaram" : "\(total) testes")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .contentTransition(.numericText())
            if session.running { ProgressView().controlSize(.small) }
            Spacer()
            Toggle("Só as falhas", isOn: $onlyFailures)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
                .disabled(!session.finishedOnce)
        }
    }

    private var visible: [Int] {
        session.exercise.tests.indices.filter { i in
            !onlyFailures || session.results[i].map { !$0.passed } ?? false
        }
    }

    private func toggle(_ i: Int) {
        withAnimation(.smooth(duration: 0.2)) {
            if expanded.contains(i) { expanded.remove(i) } else { expanded.insert(i) }
        }
    }
}

/// Avisos acima da lista, como no playground: regra proibida, erro de sintaxe, armadilhas,
/// tempo esgotado e BEGIN/COMMIT ignorados.
private struct TestNotices: View {
    @Environment(AppModel.self) private var app
    let session: ExerciseSession
    let onReveal: (Int) -> Void

    var hasContent: Bool {
        !session.finishedOnce || session.forbidMessage != nil || session.failure != nil || errorNotice != nil
            || !session.trapsHit.isEmpty || timedOut || droppedTx
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let failure = session.failure {
                Notice(symbol: "bolt.horizontal.circle", color: Theme.fail) {
                    Text(failure).font(.system(size: 12))
                }
            }
            if !session.finishedOnce, session.failure == nil {
                Notice(symbol: "info.circle", color: Theme.link) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Escreva sua resposta e rode os testes.").fontWeight(.semibold)
                        Text(app.db.isReady
                             ? "Use Testar ou ⌘↩ no editor. A aba Experimentar mostra a saída completa e o plano de execução."
                             : "O PostgreSQL ainda está iniciando; os testes ficam disponíveis em seguida.")
                            .foregroundStyle(Theme.secondary)
                    }
                    .font(.system(size: 12))
                }
            }
            if let message = session.forbidMessage {
                Notice(symbol: "hand.raised", color: Theme.fail) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Os testes não rodaram.").fontWeight(.semibold)
                        Text(message).foregroundStyle(Theme.prose)
                    }
                    .font(.system(size: 12))
                }
            }
            if let notice = errorNotice {
                Notice(symbol: "exclamationmark.triangle", color: Theme.fail) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(notice.title).font(.system(size: 12, weight: .semibold))
                            Text([notice.error.code, notice.error.message].compactMap { $0 }.joined(separator: ": "))
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button("Ir para a linha") { onReveal(notice.line) }
                            .buttonStyle(.link)
                            .font(.system(size: 12))
                    }
                }
            }
            ForEach(Array(session.trapsHit.enumerated()), id: \.offset) { _, trap in
                Notice(symbol: trap.on == "timeout" ? "clock" : "exclamationmark.bubble", color: Theme.warn) {
                    RichTextView(html: trap.message, size: 13)
                }
            }
            if timedOut, !session.exercise.traps.contains(where: { $0.on == "timeout" }) {
                Notice(symbol: "clock", color: Theme.warn) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Um teste não terminou a tempo.").fontWeight(.semibold)
                        Text("Procure um produto cartesiano (join sem condição) ou uma recursão que nunca para.")
                            .foregroundStyle(Theme.secondary)
                    }
                    .font(.system(size: 12))
                }
            }
            if droppedTx {
                Notice(symbol: "info.circle", color: Theme.link) {
                    Text("BEGIN, COMMIT e ROLLBACK do seu código foram ignorados: cada teste já roda numa transação desfeita no final.")
                        .font(.system(size: 12))
                }
            }
        }
    }

    /// O erro vira aviso no topo quando é de sintaxe ou quando todos os testes deram erro.
    private var errorNotice: (title: String, error: PGError, line: Int)? {
        guard !session.running, let hit = session.firstError, let e = hit.outcome.error else { return nil }
        let done = session.results.compactMap { $0 }
        let syntax = e.code == "42601"
        guard syntax || done.allSatisfy({ $0.why == .error }) else { return nil }
        return ((syntax ? "Erro de sintaxe" : "Seu código gerou um erro") + " na linha \(hit.line)", e, hit.line)
    }

    private var timedOut: Bool { session.results.contains { $0?.why == .timeout } }
    private var droppedTx: Bool { session.results.contains { ($0?.droppedTx ?? 0) > 0 } }
}

/// Caixa de aviso dentro do painel: conteúdo, não controle, por isso opaca e discreta.
private struct Notice<Content: View>: View {
    let symbol: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(color.opacity(0.25)))
    }
}

private struct TestRow: View {
    let index: Int
    let test: ExerciseTest
    let outcome: TestOutcome?
    let running: Bool
    let testedCode: String
    let expanded: Bool
    let onToggle: () -> Void
    let onReveal: (Int) -> Void
    let onTry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                // Na janela estreita a coluna "Esperado" sai (está no detalhe da linha) e o nome do
                // teste continua inteiro. A largura ideal fixa faz todas as linhas escolherem igual.
                ViewThatFits(in: .horizontal) {
                    summary(expected: true)
                    summary(expected: false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(test.name): \(statusWord)")
            if expanded {
                TestDetail(index: index, test: test, outcome: outcome, testedCode: testedCode, onReveal: onReveal, onTry: onTry)
                    .padding(.leading, 42)
                    .padding(.trailing, 16)
                    .padding(.bottom, 14)
            }
        }
        .background(outcome.map { $0.passed ? Color.clear : Theme.fail.opacity(0.045) } ?? .clear)
    }

    private func summary(expected: Bool) -> some View {
        HStack(spacing: 10) {
            statusIcon.frame(width: 16)
            Text(test.name)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .frame(minWidth: 150, idealWidth: 150, maxWidth: .infinity, alignment: .leading)
            if expected {
                column("Esperado", TestText.expected(test, outcome), color: Theme.secondary)
                    .frame(width: 150, alignment: .leading)
            }
            column("Obtido", gotText, color: gotColor)
                .frame(width: 190, alignment: .leading)
            Text(outcome.map { Numbers.ms($0.ms) } ?? "")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .frame(width: 58, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
        }
    }

    private func column(_ title: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.uppercased()).font(Theme.label()).tracking(0.8).foregroundStyle(Theme.secondary)
            Text(value).font(.system(size: 12, design: .monospaced)).foregroundStyle(color).lineLimit(1).truncationMode(.tail)
        }
        .help(value)
    }

    @ViewBuilder private var statusIcon: some View {
        if let r = outcome {
            if r.passed { Image(systemName: "checkmark").foregroundStyle(Theme.pass) }
            else if r.why == .timeout { Image(systemName: "clock").foregroundStyle(Theme.fail) }
            else { Image(systemName: "xmark").foregroundStyle(Theme.fail) }
        } else if running {
            Image(systemName: "circle.dotted").foregroundStyle(Theme.secondary)
        } else {
            Image(systemName: "circle").foregroundStyle(Theme.secondary)
        }
    }

    private var statusWord: String {
        guard let r = outcome else { return running ? "rodando" : "não testado" }
        return r.passed ? "passou" : "falhou"
    }

    private var gotText: String {
        guard let r = outcome else { return running ? "…" : "" }
        return TestText.got(test, r)
    }

    private var gotColor: Color {
        guard let r = outcome else { return Theme.secondary }
        return r.passed ? Theme.secondary : Theme.fail
    }
}

/// Os textos curtos de "esperado" e "obtido", como os do playground.
private enum TestText {
    static let sqlstate = [
        "23505": "unique_violation", "23514": "check_violation", "23503": "foreign_key_violation", "23502": "not_null_violation",
        "21000": "cardinality_violation", "42703": "undefined_column", "42P01": "undefined_table", "42601": "syntax_error",
        "42803": "grouping_error", "22P02": "invalid_text_representation", "42883": "undefined_function", "42804": "datatype_mismatch",
        "22012": "division_by_zero", "42P07": "duplicate_table", "42710": "duplicate_object", "42702": "ambiguous_column",
        "23P01": "exclusion_violation", "22007": "invalid_datetime_format", "22008": "datetime_field_overflow",
    ]

    static func stateName(_ code: String) -> String {
        sqlstate[code].map { "\(code) (\($0))" } ?? code
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(Numbers.integer(n)) \(n == 1 ? one : many)"
    }

    static func expected(_ t: ExerciseTest, _ r: TestOutcome?) -> String {
        switch t.check {
        case .rows, .state:
            guard let e = r?.expected else { return t.check == .rows ? "resultado da solução" : "estado da solução" }
            return plural(e.rows.count, "linha", "linhas") + (t.ordered && e.rows.count > 1 ? ", em ordem" : "")
        case .probe:
            return t.expect == "ok" ? "aceitar" : "recusar · " + (t.expect ?? "")
        case .plan:
            return t.hasText ?? t.has.joined(separator: ", ")
        case .stmts:
            let max = t.max ?? 1
            return max == 1 ? "1 comando" : "até \(max) comandos"
        }
    }

    static func got(_ t: ExerciseTest, _ r: TestOutcome) -> String {
        switch r.why {
        case .timeout: return "tempo esgotado"
        case .error: return "ERRO " + [r.error?.code, r.error?.message].compactMap { $0 }.joined(separator: ": ")
        case .setup, .empty, .verify: return r.reason
        default: break
        }
        switch t.check {
        case .rows, .state:
            if r.passed { return plural(r.gotTotal, "linha", "linhas") }
            guard let c = r.comparison else { return r.reason }
            switch c.kind {
            case .none: return "nenhum resultado"
            case .cols: return plural(r.got?.fields.count ?? 0, "coluna", "colunas") + ", esperado \(r.expected?.fields.count ?? 0)"
            case .names: return "nome de coluna diferente"
            case .order: return "ordem diferente (linha \((c.firstBadRow ?? 0) + 1))"
            case .content, .ok:
                var s = plural(r.gotTotal, "linha", "linhas")
                if !c.missing.isEmpty { s += ", \(c.missing.count) faltando" }
                if !c.extra.isEmpty { s += ", \(c.extra.count) sobrando" }
                return s
            }
        case .probe:
            guard let code = r.probeCode else { return r.reason }
            return code == "ok" ? "aceitou" : "recusou · " + code
        case .plan:
            if r.passed { return "ok" }
            return r.plan.map { $0.nodeNames.prefix(4).joined(separator: " › ") } ?? r.reason
        case .stmts:
            return plural(r.statementCount, "comando", "comandos")
        }
    }
}

private struct TestDetail: View {
    let index: Int
    let test: ExerciseTest
    let outcome: TestOutcome?
    let testedCode: String
    let onReveal: (Int) -> Void
    let onTry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let d = test.detail {
                Text(d).font(.system(size: 13)).foregroundStyle(Theme.prose).fixedSize(horizontal: false, vertical: true)
            }
            if !test.setup.isEmpty {
                field("Preparação do cenário") {
                    CodeBlock(code: test.setup.replacingOccurrences(of: "; ", with: ";\n"))
                }
            }
            if let r = outcome, !r.passed, !r.reason.isEmpty, r.why != .error {
                Text(r.reason)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.fail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let r = outcome, r.why == .error, let e = r.error {
                ErrorBox(error: e)
            }
            switch test.check {
            case .rows, .state: rowsDetail
            case .probe: probeDetail
            case .plan: planDetail
            case .stmts:
                let max = test.max ?? 1
                Text("O enunciado pede \(max == 1 ? "um único comando" : "no máximo \(max) comandos"). Comentários e linhas vazias não contam.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 8) {
                if test.check != .stmts {
                    Button { onTry() } label: { Label("Abrir no Experimentar", systemImage: "play") }
                        .help("Roda o seu código no cenário deste teste e mostra a saída completa")
                }
                if let line = errorLine {
                    Button { onReveal(line) } label: { Label("Ir para a linha \(line)", systemImage: "arrow.right.to.line") }
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
        .textSelection(.enabled)
    }

    private var errorLine: Int? {
        guard let r = outcome, r.why == .error, let e = r.error, let start = r.errorStart, !testedCode.isEmpty else { return nil }
        return SQLText.lineColumn(testedCode, offset: start + max(0, (e.position ?? 1) - 1)).line
    }

    @ViewBuilder private var rowsDetail: some View {
        if test.check == .state, let verify = test.verify {
            field("Consulta de verificação, rodada depois do seu código") { CodeBlock(code: verify) }
        }
        if let r = outcome, r.expected != nil || r.got != nil {
            let c = r.comparison
            HStack(alignment: .top, spacing: 10) {
                if let e = r.expected {
                    well("Esperado") {
                        ResultGrid(result: e, total: nil, maxRows: 120, rowTint: expectedTint(c), maxHeight: 240)
                    }
                }
                if let g = r.got {
                    well("Obtido") {
                        ResultGrid(result: g, total: r.gotTotal, maxRows: 120, rowTint: gotTint(c), maxHeight: 240)
                    }
                } else if r.why == .rows {
                    well("Obtido") {
                        Text("nenhum resultado").font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
                    }
                }
            }
            if let c, !c.ok, c.kind == .content || c.kind == .order {
                HStack(spacing: 14) {
                    legend(Theme.fail, c.kind == .order ? "primeira linha fora de ordem" : "linha sobrando ou diferente")
                    if c.kind == .content, !c.missing.isEmpty { legend(Theme.warn, "linha esperada que não aparece") }
                }
            }
        }
    }

    private func gotTint(_ c: RowComparison?) -> [Int: Color] {
        guard let c else { return [:] }
        var tint: [Int: Color] = [:]
        for i in c.extra { tint[i] = Theme.fail.opacity(0.16) }
        if let bad = c.firstBadRow { tint[bad] = Theme.fail.opacity(0.22) }
        return tint
    }

    private func expectedTint(_ c: RowComparison?) -> [Int: Color] {
        guard let c else { return [:] }
        var tint: [Int: Color] = [:]
        for i in c.missing { tint[i] = Theme.warn.opacity(0.16) }
        if let bad = c.firstBadRow { tint[bad] = Theme.warn.opacity(0.2) }
        return tint
    }

    @ViewBuilder private var probeDetail: some View {
        if let sql = test.sql {
            field("Comando testado depois do seu código") { CodeBlock(code: sql) }
        }
        HStack(alignment: .top, spacing: 10) {
            well("Esperado") {
                Text(test.expect == "ok" ? "o banco aceita" : "o banco recusa com \(TestText.stateName(test.expect ?? ""))")
                    .font(.system(size: 13))
            }
            if let code = outcome?.probeCode {
                well("Obtido") {
                    Text(code == "ok" ? "aceitou" : "recusou com \(TestText.stateName(code)): \(outcome?.probeMessage ?? "")")
                        .font(.system(size: 13))
                        .foregroundStyle(outcome?.passed == true ? Theme.text : Theme.fail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var planDetail: some View {
        field("Consulta analisada com EXPLAIN") {
            if test.target == "$last" {
                Text("a última consulta do seu código").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            } else if let target = test.target {
                CodeBlock(code: target)
            }
        }
        field("Esperado") {
            Text((test.hasText ?? test.has.joined(separator: ", ")) + (test.notText.map { "; sem \($0)" } ?? ""))
                .font(.system(size: 13))
        }
        if let plan = outcome?.plan {
            well("Plano obtido") {
                PlanLines(plan: plan, has: test.has, not: test.not)
            }
        }
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LabelText(title)
            content()
        }
    }

    private func well<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabelText(title)
            content()
        }
        .well()
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.5)).frame(width: 10, height: 10)
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.secondary)
        }
    }
}

/// Os nós do plano com o que o teste procura: verde o que ele quer ver, vermelho o que não pode
/// aparecer.
private struct PlanLines: View {
    let plan: Plan
    var has: [String] = []
    var not: [String] = []

    var body: some View {
        let lines = plan.testLines
        let nodes = plan.root.flattened
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { i, item in
                let line = i < lines.count ? lines[i] : ""
                let bad = not.contains { line.range(of: $0, options: .regularExpression) != nil }
                let good = !bad && has.contains { line.range(of: $0, options: .regularExpression) != nil }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: bad ? "xmark" : good ? "checkmark" : "arrow.turn.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(bad ? Theme.fail : good ? Theme.pass : Theme.secondary)
                        .frame(width: 12)
                    Text(item.node.displayName)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(bad ? Theme.fail : good ? Theme.pass : Theme.text)
                    if !item.node.subtitle.isEmpty, item.node.relation != nil || item.node.indexName != nil {
                        Text(item.node.subtitle).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
                    }
                    ForEach(conditions(item.node), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.inlineCode, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                .padding(.leading, CGFloat(item.depth) * 16)
                .lineLimit(1)
            }
        }
    }

    private func conditions(_ node: PlanNode) -> [String] {
        ["Index Cond", "Filter", "Join Filter"].filter { node.raw[$0] != nil }
    }
}
