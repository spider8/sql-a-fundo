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
    /// Pedido de confirmação para zerar o progresso, vindo do menu do app.
    var confirmingProgressReset = false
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

    /// Com `-test`, a tela aberta por `-route` já aparece em uso assim que o banco sobe, para
    /// conferi-la sem clicar: num exercício, os testes rodam com aquele código; no editor, a
    /// consulta é executada; no lab de concorrência, `-test 4` anda quatro passos do roteiro.
    func runLaunchTest(on route: Route) async {
        guard let launchTest else { return }
        switch route {
        case .exercise(let id):
            guard let exercise = book.exercise(id: id) else { return }
            let session = session(for: exercise)
            switch launchTest {
            case "starter": session.resetToStarter()
            case "solution": session.loadSolution()
            default:
                guard let code = try? String(contentsOfFile: launchTest, encoding: .utf8) else { return }
                session.code = code
            }
            session.runTests()
        case .editor:
            await queryEditor.execute(progress.editor ?? QueryEditorModel.defaultText, db: db)
        case .concurrency:
            concurrencyLab.bind(db)
            for _ in 0..<(Int(launchTest) ?? 0) {
                // Um passo só sai quando o anterior respondeu ou ficou esperando um lock.
                for _ in 0..<40 where !concurrencyLab.canStep { try? await Task.sleep(for: .milliseconds(100)) }
                concurrencyLab.step()
            }
        default:
            break
        }
    }

    /// Volta o app ao estado de primeira abertura: código de exercícios e exemplos, testes,
    /// dicas, respostas, capítulos lidos, recentes e o texto do editor. As sessões abertas saem
    /// junto, senão o código que elas guardam em memória seria salvo de novo. O banco loja não
    /// muda: para ele há "Restaurar o banco loja…".
    func resetProgress() {
        sessions.values.forEach { $0.cancelPending() }
        sessions.removeAll()
        queryEditor.clearHistory()
        progress.resetAll()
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
