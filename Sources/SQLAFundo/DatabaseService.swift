import Foundation
import Observation
import SQLCore

/// O PostgreSQL do app visto pelas telas: sobe o servidor, guarda as conexões e separa o banco
/// de uso (`loja`) do banco dos corretores (`loja_correcao`).
@MainActor
@Observable
final class DatabaseService {
    enum Status: Equatable {
        case starting(step: String, fraction: Double)
        case ready
        case failed(String)
    }

    private(set) var status: Status = .starting(step: "Iniciando o PostgreSQL", fraction: 0)
    private(set) var version = "18"
    /// Capítulos cujo setup falhou ao montar o banco modelo.
    private(set) var setupFailures: [String: String] = [:]
    /// Quantas execuções estão em andamento no banco de uso, para o indicador da barra.
    private(set) var busy = 0
    /// Sobe a cada restauração do banco loja: telas com dados lidos dele recarregam.
    private(set) var generation = 0

    private let info: DatabaseInfo
    private var store: StoreDatabase?
    private var sandbox: PGConnection?
    private var grader: PGConnection?
    /// Correções em fila: cada uma espera a anterior e a troca do banco que veio depois dela.
    private var gradingQueue: Task<Void, Never>?

    init(info: DatabaseInfo) {
        self.info = info
    }

    var isReady: Bool { status == .ready }

    /// A palavra da cápsula na barra.
    var shortStatus: String {
        switch status {
        case .starting(_, let fraction): fraction > 0 ? "iniciando \(Int(fraction * 100))%" : "iniciando"
        case .ready: "pronto"
        case .failed: "indisponível"
        }
    }

    var statusText: String {
        switch status {
        case .starting(let step, _): step
        case .ready: "PostgreSQL \(version) · pronto"
        case .failed: "PostgreSQL indisponível"
        }
    }

    func start() async {
        status = .starting(step: "Iniciando o PostgreSQL", fraction: 0)
        let info = info
        let report: @Sendable (String, Double) -> Void = { [weak self] step, fraction in
            Task { @MainActor in
                guard let self, case .starting = self.status else { return }
                self.status = .starting(step: step, fraction: fraction)
            }
        }
        do {
            let (store, failures, version) = try await Task.detached {
                let server = try PostgresServer()
                let store = StoreDatabase(server: server, info: info)
                let failures = try store.prepare(progress: report)
                return (store, failures, server.version)
            }.value
            self.store = store
            self.version = version
            setupFailures = failures
            sandbox = try await connect(StoreDatabase.name, purpose: "editor")
            status = .ready
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Para o servidor ao fechar o app; o próximo início o sobe de novo em cerca de um segundo.
    func shutdown() {
        sandbox = nil
        grader = nil
        store?.server.stop()
    }

    /// Roda no banco loja, na conexão compartilhada pelas telas de leitura e pelo editor.
    func run<T: Sendable>(_ body: @escaping @Sendable (PGConnection) throws -> T) async throws -> T {
        let c = try await sandboxConnection()
        busy += 1
        defer { busy -= 1 }
        return try await c.perform(body)
    }

    /// Interrompe o que estiver rodando no banco loja.
    func cancelRunning() {
        sandbox?.cancel()
    }

    /// Roda um corretor em `loja_correcao`. Depois de cada correção o banco é trocado por uma
    /// cópia nova do modelo, em segundo plano: a próxima correção vê o estado original, com as
    /// mesmas estimativas do guia. Corretores com vários testes devem rodá-los num só `grade`.
    func grade<T: Sendable>(_ body: @escaping @Sendable (PGConnection) throws -> T) async throws -> T {
        let previous = gradingQueue
        let work = Task { @MainActor () async throws -> T in
            await previous?.value
            let c = try await self.graderConnection()
            return try await c.perform(body)
        }
        gradingQueue = Task { @MainActor in
            _ = try? await work.value
            await self.renewGradingCopy()
        }
        return try await work.value
    }

    /// Volta o banco loja ao estado original (o modelo continua o mesmo).
    func resetStore() async throws {
        guard let store else { return }
        sandbox = nil
        busy += 1
        defer { busy -= 1 }
        try await Task.detached { try store.reset() }.value
        sandbox = try await connect(StoreDatabase.name, purpose: "editor")
        generation += 1
    }

    /// Uma conexão só de quem pede, para as sessões do laboratório de concorrência.
    func openSession(_ name: String) async throws -> PGConnection {
        try await connect(StoreDatabase.name, purpose: name)
    }

    private func sandboxConnection() async throws -> PGConnection {
        if let c = sandbox, c.isAlive { return c }
        let c = try await connect(StoreDatabase.name, purpose: "editor")
        sandbox = c
        return c
    }

    private func graderConnection() async throws -> PGConnection {
        if let c = grader, c.isAlive { return c }
        let c = try await connect(StoreDatabase.gradingName, purpose: "correção")
        grader = c
        return c
    }

    private func renewGradingCopy() async {
        guard let store else { return }
        grader = nil
        try? await Task.detached { try store.renewGradingCopy() }.value
    }

    private func connect(_ database: String, purpose: String) async throws -> PGConnection {
        guard let store else { throw PGError(message: "O PostgreSQL ainda não está pronto.") }
        return try await Task.detached { try store.connect(purpose, database: database) }.value
    }
}
