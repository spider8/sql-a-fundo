import SQLCore
import SwiftUI

/// Uma tabela de resultado: cabeçalho, linhas em monoespaçada, NULL em cinza e números à direita.
struct ResultGrid: View {
    let result: PGResult
    /// Total de linhas antes do corte para exibição (o executor guarda até 500).
    var total: Int?
    /// Quantas linhas mostrar antes de "mais N linhas".
    var maxRows = 200
    /// Cor de fundo por linha, para apontar diferenças contra o esperado.
    var rowTint: [Int: Color] = [:]
    var maxHeight: CGFloat = 320

    private static let numericTypes: Set<UInt32> = [20, 21, 23, 26, 700, 701, 790, 1700]

    var body: some View {
        if result.fields.isEmpty {
            Text(result.command.isEmpty ? "Sem resultado" : result.command)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView([.horizontal, .vertical]) {
                    Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                        GridRow {
                            ForEach(Array(result.fields.enumerated()), id: \.offset) { i, f in
                                Text(f.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.secondary)
                                    .gridColumnAlignment(isNumeric(i) ? .trailing : .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                            }
                        }
                        Divider().gridCellColumns(result.fields.count)
                        ForEach(Array(result.rows.prefix(maxRows).enumerated()), id: \.offset) { r, row in
                            GridRow {
                                ForEach(Array(row.enumerated()), id: \.offset) { i, value in
                                    cell(value)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 3)
                                }
                            }
                            .background(rowTint[r] ?? (r.isMultiple(of: 2) ? Color.clear : Color.white.opacity(0.025)))
                        }
                    }
                    .textSelection(.enabled)
                    .fixedSize()
                }
                .defaultScrollAnchor(.topLeading)
                .frame(maxHeight: maxHeight)
                .fixedSize(horizontal: false, vertical: true)
                if hidden > 0 {
                    Text("mais \(Numbers.integer(hidden)) linha\(hidden == 1 ? "" : "s") não mostrada\(hidden == 1 ? "" : "s")")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
    }

    private var hidden: Int {
        max(0, (total ?? result.rows.count) - min(result.rows.count, maxRows))
    }

    private func isNumeric(_ column: Int) -> Bool {
        Self.numericTypes.contains(result.fields[column].type)
    }

    @ViewBuilder private func cell(_ value: String?) -> some View {
        if let value {
            Text(value.count > 300 ? String(value.prefix(300)) + "…" : value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.text)
                .lineLimit(value.contains("\n") ? 6 : 1)
        } else {
            Text("NULL")
                .font(.system(size: 11, design: .monospaced))
                .italic()
                .foregroundStyle(Theme.tertiary)
        }
    }
}

/// A saída de um script: um bloco por comando com resultado, o erro com a posição, avisos e a
/// faixa de números (linhas, comando, tempo).
struct RunOutputView: View {
    let run: ScriptRun
    /// Código do erro que o exemplo quer provocar: aparece como esperado, não como falha.
    var expectError: String?
    var maxHeight: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let failure = run.internalError {
                ErrorBox(title: "Falha ao preparar o cenário", message: failure)
            }
            ForEach(shown) { st in
                if let r = st.result, r.hasRows {
                    VStack(alignment: .leading, spacing: 6) {
                        LabelText(label(for: st))
                        ResultGrid(result: r, total: st.total, maxHeight: maxHeight)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                }
            }
            if let e = run.error {
                ErrorBox(error: e, expected: expectError != nil && e.code == expectError, statement: run.errorStatement)
            }
            if !run.notices.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(run.notices.enumerated()), id: \.offset) { _, n in
                        Text(n.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.warn)
                            .textSelection(.enabled)
                    }
                }
            }
            RunStats(run: run)
        }
    }

    /// Com muitos comandos sem linhas (INSERTs de preparo), só os que devolveram colunas.
    private var shown: [StatementRun] {
        run.statements.filter { $0.result?.hasRows == true }
    }

    private func label(for st: StatementRun) -> String {
        let n = shown.count > 1 ? "Resultado \(st.index + 1)" : "Resultado"
        return st.total == 1 ? "\(n) · 1 linha" : "\(n) · \(Numbers.integer(st.total)) linhas"
    }
}

/// A faixa de baixo: comandos sem linhas ("UPDATE 1"), modo da transação e tempo total.
struct RunStats: View {
    let run: ScriptRun

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            let tags = run.statements.filter { $0.result?.hasRows != true && $0.error == nil }.map(\.command).filter { !$0.isEmpty }
            if !tags.isEmpty {
                stat("Comandos", tags.count > 4 ? "\(tags.prefix(3).joined(separator: " · ")) · +\(tags.count - 3)" : tags.joined(separator: " · "))
            }
            stat("Transação", modeText)
            stat("Tempo", Numbers.ms(run.ms))
            if run.droppedTx > 0 {
                stat("Ignorados", "\(run.droppedTx) BEGIN/COMMIT")
            }
        }
    }

    private var modeText: String {
        switch run.mode {
        case .rollback: "desfeita ao final"
        case .commit: run.error == nil ? "gravada (COMMIT)" : "desfeita pelo erro"
        case .raw: "controlada pelo script"
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            LabelText(title, color: Theme.tertiary)
            Text(value).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.text).lineLimit(1)
        }
    }
}

/// Erro do PostgreSQL: código SQLSTATE, mensagem, detalhe e dica.
struct ErrorBox: View {
    var title: String?
    var code: String?
    let message: String
    var detail: String?
    var hint: String?
    var expected = false
    var statement: String?

    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    init(error: PGError, expected: Bool = false, statement: StatementRun? = nil) {
        code = error.code
        message = error.message
        detail = error.detail
        hint = error.hint
        self.expected = expected
        self.statement = statement.map { $0.words }
    }

    var body: some View {
        let color = expected ? Theme.warn : Theme.fail
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: expected ? "checkmark.circle" : "xmark.octagon.fill").foregroundStyle(color)
                Text(title ?? (expected ? "Erro esperado" : "Erro")).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                if let code { Text(code).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary) }
                if let statement { Text("em \(statement)").font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1) }
            }
            Text(message).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.text)
            if let detail { Text(detail).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
            if let hint { Text("Dica: " + hint).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
            if expected {
                Text("Este exemplo existe para mostrar exatamente esta falha.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            }
        }
        .textSelection(.enabled)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous).strokeBorder(color.opacity(0.3)))
    }
}

extension ScriptRun {
    /// Linha (contando de 1) do comando que falhou, para marcar no editor.
    func errorLine(in source: String) -> LineMark? {
        guard let st = errorStatement, let e = error else { return nil }
        let offset = st.start + max(0, (e.position ?? 1) - 1)
        let line = SQLText.lineColumn(source, offset: offset).line
        return LineMark(line: line, message: e.message)
    }
}
