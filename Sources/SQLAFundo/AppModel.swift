import Foundation
import Observation
import SQLCore

/// O que o app carrega uma vez: guia, exercícios, gravações dos laboratórios e o banco.
@MainActor
@Observable
final class AppModel {
    let guide: Guide
    let book: ExerciseBook
    let labs: [String: LabRecording]
    let info: DatabaseInfo
    let catalog: Catalog
    let db: DatabaseService
    let progress: ProgressStore
    /// `-test starter`, `-test solution` ou `-test <arquivo.sql>` na linha de comando.
    private let launchTest = UserDefaults.standard.string(forKey: "test")
    /// Estado das telas do laboratório, dividido entre a tela e o painel lateral dela.
    let queryEditor = QueryEditorModel()
    let planLab = PlanLab()
    let concurrencyLab = ConcurrencyLab()
    let schemaBrowser = SchemaBrowser()
    /// Pedido de confirmação para restaurar o banco loja, vindo do menu ou da barra lateral.
    var confirmingStoreReset = false
    private var sessions: [String: ExerciseSession] = [:]

    init() {
        let dir = ResourceLocator.directory
        do {
            guide = try Guide.load(from: dir)
            book = try ExerciseBook.load(from: dir)
            labs = try LabRecording.loadAll(from: dir)
            info = try DatabaseInfo.load(from: dir)
        } catch {
            fatalError("Recursos do app faltando em \(dir.path): \(error)")
        }
        catalog = Catalog(guide: guide)
        db = DatabaseService(info: info)
        // Com `-test`, o progresso vai para um arquivo temporário: a conferência não mexe no do aluno.
        progress = launchTest == nil
            ? ProgressStore()
            : ProgressStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("sql-a-fundo-\(UUID().uuidString).json"))
    }

    /// Com `-test` e um exercício aberto por `-route`, roda os testes com aquele código assim que
    /// o banco sobe. Serve para conferir o painel de testes sem clicar.
    func runLaunchTest(on route: Route) {
        guard let launchTest, case .exercise(let id) = route, let exercise = book.exercise(id: id) else { return }
        let session = session(for: exercise)
        switch launchTest {
        case "starter": session.resetToStarter()
        case "solution": session.loadSolution()
        default:
            guard let code = try? String(contentsOfFile: launchTest, encoding: .utf8) else { return }
            session.code = code
        }
        session.runTests()
    }

    func session(for exercise: Exercise) -> ExerciseSession {
        if let s = sessions[exercise.id] { return s }
        let s = ExerciseSession(exercise: exercise, app: self)
        sessions[exercise.id] = s
        return s
    }

    /// Capítulos com setup próprio rodam no schema deles, com a loja (public) atrás.
    func searchPath(forChapter id: String) -> String {
        info.setups[id] != nil ? "\(id), public" : "public"
    }

    func has(_ route: Route) -> Bool {
        switch route {
        case .chapter(let id): guide.chapter(id: id) != nil
        case .exercise(let id): book.exercise(id: id) != nil
        default: true
        }
    }

    /// Nome da tela e da seção onde ela fica, para a barra de navegação e os recentes.
    func title(of route: Route) -> String {
        switch route {
        case .welcome: "Boas-vindas"
        case .exercise(let id): book.exercise(id: id)?.title ?? ""
        case .chapter(let id): guide.chapter(id: id)?.title ?? ""
        default: catalog.item(for: route)?.item.title ?? ""
        }
    }

    func section(of route: Route) -> String? {
        switch route {
        case .welcome: nil
        case .exercise(let id): book.exercise(id: id).map { "Exercícios › " + book.modules[$0.module] }
        default: catalog.item(for: route)?.section.title
        }
    }

    /// Fração dos exercícios do playground resolvidos e capítulos lidos.
    var overallProgress: Double {
        let solved = book.exercises.filter { progress.progress($0.id).solved }.count
        let chapters = progress.state.visitedChapters.intersection(guide.chapters.map(\.id)).count
        let total = book.exercises.count + guide.chapters.count
        return total == 0 ? 0 : Double(solved + chapters) / Double(total)
    }
}
