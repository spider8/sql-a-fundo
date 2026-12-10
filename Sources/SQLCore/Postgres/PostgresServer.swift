import Foundation

/// Um PostgreSQL só do app: o binário do Homebrew com um diretório de dados próprio em
/// ~/Library/Application Support/SQLaFundo. Escuta apenas num socket Unix, sem porta TCP.
public final class PostgresServer: Sendable {
    public let binDirectory: URL
    public let dataDirectory: URL
    public let socketDirectory: URL
    public let logFile: URL
    public let port: Int

    public enum Failure: Error, LocalizedError {
        case notInstalled
        case command(String, String)

        public var errorDescription: String? {
            switch self {
            case .notInstalled:
                "PostgreSQL 18 não encontrado. Instale com: brew install postgresql@18"
            case .command(let what, let output):
                "\(what) falhou: \(output)"
            }
        }
    }

    public static let candidates = [
        "/opt/homebrew/opt/postgresql@18/bin",
        "/usr/local/opt/postgresql@18/bin",
    ]

    public init(root: URL = PostgresServer.defaultRoot, port: Int = 54318) throws {
        guard let bin = Self.candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0 + "/postgres") }) else {
            throw Failure.notInstalled
        }
        binDirectory = URL(fileURLWithPath: bin)
        dataDirectory = root.appendingPathComponent("pgdata")
        socketDirectory = root.appendingPathComponent("run")
        logFile = root.appendingPathComponent("postgres.log")
        self.port = port
    }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SQLaFundo")
    }

    public var version: String {
        (try? run("postgres", ["--version"]))?.split(separator: " ").dropFirst(2).first.map(String.init) ?? "18"
    }

    public var isInitialized: Bool {
        FileManager.default.fileExists(atPath: dataDirectory.appendingPathComponent("PG_VERSION").path)
    }

    /// Cria o cluster se preciso e sobe o servidor. Se um servidor deste diretório já estiver no
    /// ar (o app anterior fechou sem pará-lo), aproveita.
    public func start() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: socketDirectory, withIntermediateDirectories: true)
        if !isInitialized {
            try? fm.removeItem(at: dataDirectory)
            try run("initdb", [
                "-D", dataDirectory.path, "-U", "postgres", "--auth=trust", "-E", "UTF8",
                "--locale-provider=builtin", "--builtin-locale=C.UTF-8", "--no-instructions",
            ], what: "initdb")
        }
        if !isRunning {
            try launch()
        }
        try configure()
    }

    /// Ajustes recarregáveis, aplicados também a um servidor que já estava no ar. O guia foi
    /// escrito no PGlite: sem workers paralelos, sem JIT e sem autovacuum (estatísticas e visibility
    /// map só mudam quando um exemplo pede). Com o mesmo ambiente, os planos saem iguais aos do
    /// texto. wal_keep_size segura a faixa de WAL que o capítulo 22 lê.
    private func configure() throws {
        let admin = try connect(database: "postgres", applicationName: "SQL a fundo · admin")
        let settings = [
            ("autovacuum", "off"),
            ("jit", "off"),
            ("max_parallel_workers", "0"),
            ("max_parallel_workers_per_gather", "0"),
            ("wal_keep_size", "256MB"),
            // O guia diz que lc_time, lc_numeric e lc_monetary são C (capítulos 3, 6 e 13); sem
            // isto, os três viriam do locale da máquina em que o initdb rodou.
            ("lc_time", "C"),
            ("lc_numeric", "C"),
            ("lc_monetary", "C"),
        ]
        let list = settings.map { "current_setting('\($0.0)')" }.joined(separator: ", ")
        let current = try admin.execNow("SELECT \(list)").result.rows.first ?? []
        guard current != settings.map({ Optional($0.1) }) else { return }
        for (name, value) in settings {
            try admin.execNow("ALTER SYSTEM SET \(name) = '\(value)'")
        }
        try admin.execNow("SELECT pg_reload_conf()")
    }

    private func launch() throws {
        let options = [
            "-c listen_addresses=''",
            "-k '\(socketDirectory.path)'",
            "-p \(port)",
            "-c unix_socket_permissions=0700",
            "-c max_connections=40",
            "-c timezone=America/Sao_Paulo",
            "-c log_min_messages=warning",
        ].joined(separator: " ")
        try run("pg_ctl", ["start", "-w", "-t", "60", "-D", dataDirectory.path, "-l", logFile.path, "-o", options], what: "pg_ctl start")
    }

    public var isRunning: Bool {
        (try? run("pg_ctl", ["status", "-D", dataDirectory.path])) != nil
    }

    public func stop() {
        _ = try? run("pg_ctl", ["stop", "-m", "fast", "-w", "-D", dataDirectory.path])
    }

    /// Apaga o cluster inteiro; o próximo start recria do zero.
    public func destroy() throws {
        stop()
        try? FileManager.default.removeItem(at: dataDirectory)
    }

    public func connect(database: String, applicationName: String = "SQL a fundo") throws -> PGConnection {
        try PGConnection(socketDirectory: socketDirectory.path, port: port, database: database, applicationName: applicationName)
    }

    @discardableResult
    private func run(_ tool: String, _ args: [String], what: String? = nil) throws -> String {
        let p = Process()
        p.executableURL = binDirectory.appendingPathComponent(tool)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "en_US.UTF-8"
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard p.terminationStatus == 0 else {
            throw Failure.command(what ?? tool, text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return text
    }
}
