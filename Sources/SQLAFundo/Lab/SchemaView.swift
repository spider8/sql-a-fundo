import AppKit
import Observation
import SQLCore
import SwiftUI

/// O esquema da loja lido do catálogo: tamanhos e contagens ao vivo, e o detalhe de cada tabela
/// sob demanda. Tudo é descartado quando o banco loja é restaurado.
@MainActor
@Observable
final class SchemaBrowser {
    enum Tab: String, CaseIterable, Hashable {
        case tables = "Tabelas"
        case diagram = "Diagrama"
    }

    struct Stats: Sendable {
        let rows: Int
        let bytes: Int64
    }

    struct Column: Sendable, Hashable {
        let name: String
        let type: String
        let notNull: Bool
        let defaultValue: String?
    }

    struct Index: Sendable, Hashable {
        let name: String
        let definition: String
        let bytes: Int64
    }

    struct Constraint: Sendable, Hashable {
        let name: String
        let kind: String
        let definition: String
        /// Preenchido nas FKs de outras tabelas que apontam para esta.
        let from: String?
    }

    struct Detail: Sendable {
        let columns: [Column]
        let indexes: [Index]
        let constraints: [Constraint]
        let referencedBy: [Constraint]
    }

    var tab: Tab = .tables
    var selection: String? = "produtos"
    private(set) var stats: [String: Stats] = [:]
    private(set) var details: [String: Detail] = [:]
    private(set) var samples: [String: PGResult] = [:]
    private(set) var error: PGError?
    private(set) var loadingSample = false
    @ObservationIgnored private var generation = -1

    /// Lê contagens e tamanhos de todas as tabelas; se o banco foi restaurado, esquece o resto.
    func load(_ db: DatabaseService, tables: [String]) async {
        guard db.isReady else { return }
        if generation != db.generation {
            generation = db.generation
            details = [:]
            samples = [:]
            stats = [:]
        }
        let sql = tables.map { t in
            "SELECT '\(t)', count(*), pg_total_relation_size('public.\(t)') FROM public.\(t)"
        }
        .joined(separator: "\nUNION ALL\n")
        do {
            let rows = try await db.run { try $0.execNow(sql).result.rows }
            var next: [String: Stats] = [:]
            for row in rows {
                guard let name = row[0] else { continue }
                next[name] = Stats(rows: row[1].flatMap { Int($0) } ?? 0, bytes: row[2].flatMap { Int64($0) } ?? 0)
            }
            stats = next
            error = nil
        } catch {
            self.error = error as? PGError ?? PGError(message: error.localizedDescription)
        }
        if let selection { await loadDetail(selection, db) }
    }

    func loadDetail(_ table: String, _ db: DatabaseService) async {
        guard db.isReady, details[table] == nil else { return }
        let rel = "'public.\(table)'::regclass"
        do {
            let detail = try await db.run { c in
                let columns = try c.execNow("""
                    SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid)
                    FROM pg_attribute a
                    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
                    WHERE a.attrelid = \(rel) AND a.attnum > 0 AND NOT a.attisdropped
                    ORDER BY a.attnum
                    """).result.rows.map {
                    Column(name: $0[0] ?? "", type: $0[1] ?? "", notNull: $0[2] == "t", defaultValue: $0[3])
                }
                let indexes = try c.execNow("""
                    SELECT indexname, indexdef, pg_relation_size(format('%I.%I', schemaname, indexname)::regclass)
                    FROM pg_indexes
                    WHERE schemaname = 'public' AND tablename = '\(table)'
                    ORDER BY indexname
                    """).result.rows.map {
                    Index(name: $0[0] ?? "", definition: $0[1] ?? "", bytes: $0[2].flatMap { Int64($0) } ?? 0)
                }
                // Em PostgreSQL 18 os NOT NULL também viram linhas de pg_constraint (contype 'n'):
                // eles já aparecem na lista de colunas.
                let constraints = try c.execNow("""
                    SELECT conname, contype::text, pg_get_constraintdef(oid), NULL
                    FROM pg_constraint
                    WHERE conrelid = \(rel) AND contype <> 'n'
                    ORDER BY array_position(ARRAY['p', 'u', 'f', 'c', 'x'], contype::text), conname
                    """).result.rows
                let referencedBy = try c.execNow("""
                    SELECT conname, contype::text, pg_get_constraintdef(oid), conrelid::regclass::text
                    FROM pg_constraint
                    WHERE confrelid = \(rel) AND contype = 'f' AND conrelid <> confrelid
                    ORDER BY 4, 1
                    """).result.rows
                let read = { (rows: [[String?]]) in
                    rows.map { Constraint(name: $0[0] ?? "", kind: $0[1] ?? "", definition: $0[2] ?? "", from: $0[3]) }
                }
                return Detail(columns: columns, indexes: indexes, constraints: read(constraints), referencedBy: read(referencedBy))
            }
            details[table] = detail
        } catch {
            self.error = error as? PGError ?? PGError(message: error.localizedDescription)
        }
    }

    func loadSample(_ table: String, _ db: DatabaseService) async {
        guard db.isReady else { return }
        loadingSample = true
        defer { loadingSample = false }
        do {
            samples[table] = try await db.run { try $0.execNow("SELECT * FROM public.\(table) LIMIT 100").result }
        } catch {
            self.error = error as? PGError ?? PGError(message: error.localizedDescription)
        }
    }

    func hideSample(_ table: String) {
        samples[table] = nil
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary)
    }

    static func selectStatement(_ table: DatabaseInfo.Table) -> String {
        "SELECT " + table.columns.map(\.name).joined(separator: ", ") + "\nFROM " + table.name + "\nLIMIT 100;"
    }
}

/// "Esquema da loja": as tabelas com o detalhe da selecionada, ou o diagrama ER.
struct SchemaView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var browser = app.schemaBrowser
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(
                    title: "Esquema da loja",
                    subtitle: "As \(app.info.storeTables.count) tabelas do schema public, lidas do catálogo do banco loja."
                ) {
                    Picker("Vista", selection: $browser.tab) {
                        ForEach(SchemaBrowser.Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if let error = browser.error {
                    ErrorBox(error: error)
                }
                switch browser.tab {
                case .tables:
                    // Na largura mínima da janela a lista ao lado espremia o detalhe até quebrar os
                    // nomes das colunas no meio: ali a lista vira um menu acima dele.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            SchemaTableList(browser: browser, tables: app.info.storeTables)
                                .frame(width: 230)
                            tableDetail(browser)
                                .frame(minWidth: 440, idealWidth: 440, maxWidth: .infinity, alignment: .leading)
                        }
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("Tabela", selection: $browser.selection) {
                                ForEach(app.info.storeTables) { Text($0.name).tag(Optional($0.name)) }
                            }
                            .pickerStyle(.menu)
                            .fixedSize()
                            tableDetail(browser)
                        }
                    }
                case .diagram:
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            LabelText("Diagrama entidade-relacionamento")
                            if let image = FigureImage.image(app.info.er, scheme: scheme) {
                                Image(nsImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel("Diagrama das tabelas da loja e das chaves estrangeiras entre elas")
                            } else {
                                Text("Não foi possível desenhar o diagrama.").foregroundStyle(Theme.secondary)
                            }
                            Text("As setas saem da chave estrangeira e apontam para a tabela referenciada.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: "\(app.db.generation)-\(app.db.isReady)") {
            await browser.load(app.db, tables: app.info.storeTables.map(\.name))
        }
        .task(id: browser.selection) {
            if let selection = browser.selection { await browser.loadDetail(selection, app.db) }
        }
        .animation(.smooth, value: browser.tab)
    }
}

extension SchemaView {
    @ViewBuilder fileprivate func tableDetail(_ browser: SchemaBrowser) -> some View {
        if let name = browser.selection, let table = app.info.storeTables.first(where: { $0.name == name }) {
            SchemaTableDetail(browser: browser, table: table)
        } else {
            EmptyState(symbol: "tablecells", title: "Escolha uma tabela",
                       message: "Colunas, índices, constraints e uma amostra dos dados aparecem aqui.")
                .frame(minHeight: 240)
        }
    }
}

private struct SchemaTableList: View {
    @Bindable var browser: SchemaBrowser
    let tables: [DatabaseInfo.Table]

    var body: some View {
        Card(padding: 6) {
            VStack(spacing: 2) {
                ForEach(tables) { table in
                    let selected = browser.selection == table.name
                    let stats = browser.stats[table.name]
                    Button {
                        browser.selection = table.name
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "tablecells")
                                .font(.system(size: 12))
                                .foregroundStyle(selected ? Theme.link : Theme.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(table.name)
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.text)
                                Text("\(Numbers.integer(stats?.rows ?? table.rows)) linhas · \(table.columns.count) colunas")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.secondary)
                                    .monospacedDigit()
                            }
                            Spacer(minLength: 4)
                            if let stats {
                                Text(SchemaBrowser.size(stats.bytes))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? Theme.selection : .clear,
                                    in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

private struct SchemaTableDetail: View {
    @Environment(AppModel.self) private var app
    let browser: SchemaBrowser
    let table: DatabaseInfo.Table

    var body: some View {
        let detail = browser.details[table.name]
        let stats = browser.stats[table.name]
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(table.name).font(.system(size: 18, weight: .bold, design: .monospaced))
                if let stats {
                    Text("\(Numbers.integer(stats.rows)) linhas · \(SchemaBrowser.size(stats.bytes)) com índices e TOAST")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                }
                Spacer()
                if browser.samples[table.name] == nil {
                    Button {
                        Task { await browser.loadSample(table.name, app.db) }
                    } label: {
                        Label("Ver dados", systemImage: "eye")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(browser.loadingSample || !app.db.isReady)
                }
            }

            if let sample = browser.samples[table.name] {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            LabelText("Dados · primeiras \(sample.rows.count) linhas")
                            Spacer()
                            Button("Esconder") { browser.hideSample(table.name) }
                                .buttonStyle(.link)
                                .font(.system(size: 12))
                        }
                        ResultGrid(result: sample, total: sample.rows.count, maxRows: 100, maxHeight: 340)
                    }
                }
            }

            if let detail {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        LabelText("Colunas")
                        columns(detail.columns)
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        LabelText("Índices")
                        if detail.indexes.isEmpty {
                            empty("Nenhum índice.")
                        }
                        ForEach(detail.indexes, id: \.name) { index in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(index.name).font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    Spacer()
                                    Text(SchemaBrowser.size(index.bytes))
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.secondary)
                                        .monospacedDigit()
                                }
                                Text(CodePalette.attributed(index.definition, size: 11))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .well()
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        LabelText("Constraints")
                        if detail.constraints.isEmpty {
                            empty("Nenhuma constraint além de NOT NULL.")
                        }
                        ForEach(detail.constraints, id: \.name) { constraint($0) }
                        if !detail.referencedBy.isEmpty {
                            LabelText("Referenciada por")
                                .padding(.top, 6)
                            ForEach(detail.referencedBy, id: \.name) { constraint($0) }
                        }
                    }
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func columns(_ columns: [SchemaBrowser.Column]) -> some View {
        let keys = Dictionary(table.columns.map { ($0.name, $0.key) }, uniquingKeysWith: { a, _ in a })
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
            GridRow {
                ForEach(["coluna", "tipo", "nulo", "chave", "padrão"], id: \.self) { title in
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .padding(.vertical, 5)
                }
            }
            Divider().gridCellColumns(5)
            ForEach(Array(columns.enumerated()), id: \.offset) { i, column in
                GridRow {
                    Text(column.name)
                        .font(.system(size: 12, weight: keys[column.name]?.contains("PK") == true ? .bold : .regular, design: .monospaced))
                        .foregroundStyle(Theme.text)
                    Text(column.type)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(TokenPalette.type)
                    Text(column.notNull ? "não" : "sim")
                        .font(.system(size: 12))
                        .foregroundStyle(column.notNull ? Theme.secondary : Theme.warn)
                    Text(keys[column.name].flatMap { $0.isEmpty ? nil : $0 } ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.link)
                    Text(column.defaultValue ?? "")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.vertical, 4)
                .background(i.isMultiple(of: 2) ? Color.clear : Theme.stripe)
            }
        }
        .textSelection(.enabled)
    }

    private func constraint(_ c: SchemaBrowser.Constraint) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Self.kindName(c.kind))
                .font(Theme.label())
                .tracking(0.8)
                .foregroundStyle(Self.kindColor(c.kind))
                .frame(width: 58, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(c.from.map { "\($0) · \(c.name)" } ?? c.name)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                Text(CodePalette.attributed(c.definition, size: 12))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .well()
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
    }

    private static func kindName(_ kind: String) -> String {
        switch kind {
        case "p": "PK"
        case "u": "UNIQUE"
        case "f": "FK"
        case "c": "CHECK"
        case "x": "EXCLUDE"
        case "t": "TRIGGER"
        default: kind.uppercased()
        }
    }

    private static func kindColor(_ kind: String) -> Color {
        switch kind {
        case "p": TokenPalette.number
        case "f": TokenPalette.identifier
        case "u": TokenPalette.type
        default: TokenPalette.keyword
        }
    }
}

/// O painel da direita: o banco em resumo e atalhos para a tabela escolhida.
struct SchemaInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav
    @State private var copied = false

    var body: some View {
        let browser = app.schemaBrowser
        let tables = app.info.storeTables
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("Banco") {
                    VStack(alignment: .leading, spacing: 8) {
                        fact("Nome", "loja")
                        fact("Servidor", app.db.statusText)
                        fact("Tabelas", "\(tables.count) em public")
                        if !browser.stats.isEmpty {
                            fact("Linhas", Numbers.integer(browser.stats.values.map(\.rows).reduce(0, +)))
                            fact("Tamanho", SchemaBrowser.size(browser.stats.values.map(\.bytes).reduce(0, +)))
                        }
                    }
                }

                if let name = browser.selection, let table = tables.first(where: { $0.name == name }) {
                    section("Tabela \(table.name)") {
                        CodeBlock(code: SchemaBrowser.selectStatement(table))
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(SchemaBrowser.selectStatement(table), forType: .string)
                            copied = true
                        } label: {
                            Label(copied ? "Copiado" : "Copiar SELECT", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .task(id: copied) {
                            guard copied else { return }
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    }
                }

                section("Extensões") {
                    Text(app.info.extensions.joined(separator: ", "))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.prose)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                section("Schemas dos capítulos") {
                    Text("Capítulos com tabelas próprias rodam no schema deles, com a loja (public) atrás no search_path.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(chapterSchemas, id: \.self) { id in
                            Button {
                                nav.go(.chapter(id))
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(id)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Theme.link)
                                    Text(app.guide.chapter(id: id)?.title ?? "")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.prose)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
        }
    }

    private var chapterSchemas: [String] {
        app.info.setups.keys.sorted { (Int($0.dropFirst()) ?? 0) < (Int($1.dropFirst()) ?? 0) }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            Spacer(minLength: 12)
            Text(value).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).monospacedDigit()
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText(title)
            content()
        }
    }
}
