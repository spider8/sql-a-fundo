import SQLCore
import SwiftUI

struct Sidebar: View {
    @Environment(Navigator.self) private var nav
    @Environment(AppModel.self) private var app
    @State private var openModules: Set<Int> = [0]

    var body: some View {
        VStack(spacing: 0) {
            DatabaseHeader()
            List(selection: Binding(get: { nav.route }, set: { if let r = $0 { nav.go(r) } })) {
                NavigationLink(value: Route.welcome) {
                    Label {
                        Text("Boas-vindas")
                    } icon: {
                        Image(systemName: "sparkles").whiteWhenSelected()
                    }
                    .whiteWhenSelected()
                }

                ForEach(app.catalog.parts) { section in
                    SidebarSection(section: section)
                }

                Section("Exercícios") {
                    ForEach(app.book.modules.indices, id: \.self) { m in
                        DisclosureGroup(isExpanded: moduleBinding(m)) {
                            ForEach(app.book.exercises(inModule: m)) { ex in
                                NavigationLink(value: Route.exercise(ex.id)) {
                                    ExerciseRow(exercise: ex, progress: app.progress.progress(ex.id))
                                }
                            }
                        } label: {
                            ModuleLabel(title: app.book.modules[m], exercises: app.book.exercises(inModule: m))
                        }
                    }
                }

                SidebarSection(section: app.catalog.tools)
            }
            .listStyle(.sidebar)

            Divider()
            ProgressFooter(value: app.overallProgress)
        }
        .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 340)
        .onChange(of: nav.route, initial: true) { _, route in
            if case .exercise(let id) = route, let ex = app.book.exercise(id: id) { openModules.insert(ex.module) }
        }
    }

    private func moduleBinding(_ m: Int) -> Binding<Bool> {
        Binding(get: { openModules.contains(m) }, set: { if $0 { openModules.insert(m) } else { openModules.remove(m) } })
    }
}

private struct SidebarSection: View {
    @Environment(AppModel.self) private var app
    let section: NavSection

    var body: some View {
        Section(section.title) {
            ForEach(section.items) { item in
                NavigationLink(value: item.route) {
                    Label {
                        HStack {
                            Text(item.title).lineLimit(1)
                            Spacer(minLength: 4)
                            if case .chapter(let id) = item.route, app.progress.state.visitedChapters.contains(id) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 11))
                                    .rowTint(Theme.pass)
                                    .help("Lido")
                                    .accessibilityLabel("lido")
                            }
                        }
                    } icon: {
                        Image(systemName: item.symbol).rowTint(section.color)
                    }
                    .whiteWhenSelected()
                }
            }
        }
    }
}

private struct ModuleLabel: View {
    @Environment(AppModel.self) private var app
    let title: String
    let exercises: [Exercise]

    var body: some View {
        let solved = exercises.filter { app.progress.progress($0.id).solved }.count
        HStack {
            Text(title).lineLimit(1)
            Spacer()
            Text("\(solved)/\(exercises.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(solved == exercises.count ? Theme.pass : Theme.secondary)
                .accessibilityLabel("\(solved) de \(exercises.count) resolvidos")
        }
    }
}

private struct ExerciseRow: View {
    let exercise: Exercise
    let progress: ExerciseProgress

    var body: some View {
        Label {
            Text(exercise.title).lineLimit(1)
        } icon: {
            if progress.solved {
                Image(systemName: "checkmark.circle.fill").rowTint(Theme.pass)
            } else if progress.passed > 0 {
                Image(systemName: "circle.lefthalf.filled").rowTint(Theme.warn)
            } else {
                Image(systemName: "circle").rowTint(Catalog.exercises)
            }
        }
        .whiteWhenSelected()
    }
}

/// Cor de um ícone ou selo numa linha da barra lateral. Na linha selecionada vira branco:
/// sobre o azul da seleção as cores do app somem, ainda mais com "Aumentar contraste".
private struct RowTint: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence
    let color: Color

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.white) : AnyShapeStyle(color))
    }
}

private extension View {
    func rowTint(_ color: Color) -> some View { modifier(RowTint(color: color)) }
}

/// Branco na linha selecionada, e a cor do sistema fora dela. O sistema já faz isso, menos no
/// escuro com "Aumentar contraste", em que deixa texto e ícone num azul-claro apagado sobre
/// o azul da seleção. O ícone de um `Label` não herda o estilo do rótulo: leva o seu.
private struct WhiteWhenSelected: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        if prominence == .increased {
            content.foregroundStyle(.white)
        } else {
            content
        }
    }
}

private extension View {
    func whiteWhenSelected() -> some View { modifier(WhiteWhenSelected()) }
}

/// Quanto do curso já foi feito: capítulos lidos e exercícios resolvidos.
private struct ProgressFooter: View {
    let value: Double

    var body: some View {
        let percent = "\(Int((value * 100).rounded())) %"
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Progresso")
                Spacer()
                Text(percent).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            ProgressView(value: value)
                .tint(Theme.pass)
                .accessibilityLabel("Progresso")
                .accessibilityValue(percent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .help("Capítulos lidos e exercícios resolvidos")
    }
}

/// O banco por trás de tudo, no topo da barra lateral como o projeto aberto no app de
/// referência: "loja", o estado do PostgreSQL e, ao clicar, as ações sobre ele.
private struct DatabaseHeader: View {
    @Environment(AppModel.self) private var app
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: "cylinder.split.1x2.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Theme.accent.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("loja").font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.text)
                    HStack(spacing: 5) {
                        Circle().fill(dotColor).frame(width: 6, height: 6)
                        Text(app.db.statusText)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if app.db.busy > 0 {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(hovering || open ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
        .help("Banco loja no PostgreSQL embutido")
        .accessibilityLabel("Banco loja, \(app.db.statusText)")
        .popover(isPresented: $open, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.db.statusText).font(.headline)
                Text("Exemplos e o editor rodam no banco loja. As correções usam uma cópia nova do banco original a cada verificação.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Restaurar o banco…") {
                        open = false
                        app.confirmingStoreReset = true
                    }
                    .disabled(!app.db.isReady)
                    Button("Interromper consulta") { app.db.cancelRunning() }
                        .disabled(app.db.busy == 0)
                    if case .failed = app.db.status {
                        Button("Tentar de novo") { Task { await app.db.start() } }
                    }
                }
                .controlSize(.small)
            }
            .padding(16)
            .frame(width: 320)
        }
    }

    private var dotColor: Color {
        switch app.db.status {
        case .ready: Theme.pass
        case .starting: Theme.warn
        case .failed: Theme.fail
        }
    }
}
