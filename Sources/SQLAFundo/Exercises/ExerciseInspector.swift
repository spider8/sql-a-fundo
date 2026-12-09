import SQLCore
import SwiftUI

/// O painel da direita de um exercício: conceito, progresso, o ambiente dos testes, as seções do
/// guia que explicam o assunto e os atalhos.
struct ExerciseInspector: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var nav
    let session: ExerciseSession

    var body: some View {
        let ex = session.exercise
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Conceito") {
                    Text(ex.concept).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("Módulo \(ex.module + 1) · \(app.book.modules[ex.module])")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }

                section("Progresso") { progress }

                section("Como os testes rodam") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(environment, id: \.text) { item in
                            fact(item.symbol, item.text)
                        }
                    }
                }

                if !ex.manual.isEmpty {
                    section("No guia") {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(ex.manual, id: \.self) { id in
                                if let found = app.guide.section(id: id) {
                                    ManualSection(chapter: found.chapter, section: found.section) {
                                        nav.go(.chapter(found.chapter.id), anchor: found.section.id)
                                    }
                                }
                            }
                        }
                    }
                }

                section("Atalhos") {
                    VStack(alignment: .leading, spacing: 6) {
                        shortcut("⌘↩", "Rodar os testes")
                        shortcut("⌘/", "Comentar ou descomentar a linha")
                        shortcut("⌘F", "Buscar no editor")
                        shortcut("⌘Z", "Desfazer no editor")
                        shortcut("⌥⌘0", "Mostrar ou esconder este painel")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    @ViewBuilder private var progress: some View {
        let saved = session.progress
        let hints = session.exercise.hints.count
        VStack(alignment: .leading, spacing: 8) {
            if saved.solved {
                fact("checkmark.seal.fill", "Resolvido", color: Theme.pass)
            } else if saved.total > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(saved.passed) de \(saved.total) testes na última correção")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.prose)
                    ProgressView(value: Double(saved.passed), total: Double(max(saved.total, 1)))
                        .tint(Theme.warn)
                }
            } else {
                fact("circle", "Ainda não testado")
            }
            if hints > 0 {
                fact("lightbulb", "\(min(saved.hintsShown, hints)) de \(hints) dicas abertas")
            }
            if saved.sawSolution {
                fact("eye", "Você já viu a solução")
            }
        }
    }

    private struct Fact {
        let symbol: String
        let text: String
    }

    private var environment: [Fact] {
        let ex = session.exercise
        var out: [Fact] = []
        out.append(Fact(symbol: "arrow.uturn.backward", text: "Cada teste roda numa transação desfeita no final; BEGIN e COMMIT do seu código são ignorados."))
        if !ex.prep.isEmpty {
            out.append(Fact(symbol: "arrow.clockwise", text: "As tabelas deste exercício são recriadas do zero antes de cada teste."))
        }
        for id in ex.needs {
            let title = app.guide.chapter(id: id).map { "capítulo \($0.num), \($0.title)" } ?? id
            out.append(Fact(symbol: "tablecells", text: "Usa as tabelas do \(title) (schema \(id))."))
        }
        if ex.searchPath != "public" {
            out.append(Fact(symbol: "signpost.right", text: "search_path: \(ex.searchPath)"))
        }
        out.append(Fact(symbol: "clock", text: "Cada teste tem até \(seconds(ex.limitMs)); passou disso, conta como falha."))
        out.append(Fact(symbol: "checklist", text: "Os testes " + kinds + "."))
        return out
    }

    private var kinds: String {
        let checks = Set(session.exercise.tests.map(\.check))
        var what: [String] = []
        if checks.contains(.rows) { what.append("comparam o resultado do seu último comando com o da solução") }
        if checks.contains(.state) { what.append("rodam uma consulta de verificação depois do seu código") }
        if checks.contains(.probe) { what.append("tentam comandos que o banco deve aceitar ou recusar") }
        if checks.contains(.plan) { what.append("conferem o plano de execução com EXPLAIN") }
        if checks.contains(.stmts) { what.append("contam os comandos") }
        guard what.count > 1 else { return what.first ?? "" }
        return what.dropLast().joined(separator: ", ") + " e " + what.last!
    }

    private func seconds(_ ms: Int) -> String {
        (Double(ms) / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "pt_BR"))) + " s"
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LabelText(title)
            content()
        }
    }

    private func fact(_ symbol: String, _ text: String, color: Color = Theme.secondary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(color).frame(width: 16)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.prose).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func shortcut(_ keys: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text(keys)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text)
                .frame(width: 44, alignment: .leading)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
        }
    }
}

/// Uma seção do guia, em versão de leitura: texto, código e exemplos, sem a parte interativa.
private struct ManualSection: View {
    let chapter: Chapter
    let section: SQLCore.Section
    let onOpen: () -> Void
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("§\(chapter.num).\(number)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.tertiary)
            Text(plain(section.title))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if open {
                ManualBlocks(blocks: section.blocks)
                    .padding(.top, 4)
            }
            HStack(spacing: 8) {
                Button(open ? "Recolher" : "Ler aqui") { withAnimation(.smooth) { open.toggle() } }
                Button { onOpen() } label: { Label("Abrir no guia", systemImage: "book") }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
    }

    private var number: String {
        section.id.split(separator: "-").last.map(String.init) ?? ""
    }
}

private struct ManualBlocks: View {
    let blocks: [GuideBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .prose(let html):
                    RichTextView(html: html, size: 14)
                case .heading(_, let text, _):
                    Text(plain(text)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text).padding(.top, 4)
                case .quote(let html):
                    RichTextView(html: html, size: 14, color: Theme.secondary)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
                case .definitions(let items):
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(items, id: \.term) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plain(item.term)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                                RichTextView(html: item.html, size: 13.5)
                            }
                        }
                    }
                case .code(let lang, _, let text):
                    CodeBlock(code: text, language: lang, size: 11.5)
                case .example(let ex):
                    VStack(alignment: .leading, spacing: 5) {
                        LabelText(ex.title, color: Theme.tertiary)
                        CodeBlock(code: ex.sql, size: 11.5)
                    }
                case .callout(_, let label, let title, let inner):
                    VStack(alignment: .leading, spacing: 6) {
                        LabelText(label, color: Theme.warn)
                        if !title.isEmpty {
                            Text(plain(title)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
                        }
                        ManualBlocks(blocks: inner)
                    }
                    .padding(10)
                    .background(Theme.warn.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
                default:
                    EmptyView()
                }
            }
        }
    }
}

private func plain(_ html: String) -> String {
    html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
}
