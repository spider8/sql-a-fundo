import SQLCore
import SwiftUI

struct Sidebar: View {
    @Environment(Navigator.self) private var nav
    @Environment(AppModel.self) private var app
    @State private var openModules: Set<Int> = [0]

    var body: some View {
        VStack(spacing: 0) {
            List(selection: Binding(get: { nav.route }, set: { if let r = $0 { nav.go(r) } })) {
                NavigationLink(value: Route.welcome) {
                    Label("Boas-vindas", systemImage: "sparkles")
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
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.pass)
                                    .help("Lido")
                            }
                        }
                    } icon: {
                        Image(systemName: item.symbol).foregroundStyle(section.color)
                    }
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
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(solved == exercises.count ? Theme.pass : Theme.tertiary)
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
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.pass)
            } else if progress.passed > 0 {
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(Theme.warn)
            } else {
                Image(systemName: "circle").foregroundStyle(Catalog.exercises)
            }
        }
    }
}

private struct ProgressFooter: View {
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Progresso").font(.system(size: 11, weight: .medium))
                Spacer()
                Text("\(Int((value * 100).rounded()))%").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
            }
            ProgressView(value: value).tint(Theme.pass)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
