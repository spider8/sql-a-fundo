import CLibPQ
import Foundation

public struct PGField: Codable, Hashable, Sendable {
    public let name: String
    /// OID do tipo, como o `dataTypeID` das gravações do guia.
    public let type: UInt32

    public init(name: String, type: UInt32) {
        self.name = name
        self.type = type
    }

    enum CodingKeys: String, CodingKey { case name, type = "dataTypeID" }
}

/// O resultado de um comando: colunas e linhas em texto, como o psql mostra.
public struct PGResult: Hashable, Sendable {
    public var fields: [PGField]
    public var rows: [[String?]]
    /// A etiqueta do comando ("SELECT 3", "UPDATE 1", "BEGIN").
    public var command: String
    /// Linhas afetadas, quando o comando informa.
    public var affected: Int?

    public init(fields: [PGField] = [], rows: [[String?]] = [], command: String = "", affected: Int? = nil) {
        self.fields = fields
        self.rows = rows
        self.command = command
        self.affected = affected
    }

    public var hasRows: Bool { !fields.isEmpty }
}

/// Um erro do PostgreSQL, com SQLSTATE e a posição no comando (contando de 1, em caracteres).
public struct PGError: Error, Hashable, Sendable, CustomStringConvertible {
    public var code: String?
    public var message: String
    public var detail: String?
    public var hint: String?
    public var position: Int?

    public init(code: String? = nil, message: String, detail: String? = nil, hint: String? = nil, position: Int? = nil) {
        self.code = code
        self.message = message
        self.detail = detail
        self.hint = hint
        self.position = position
    }

    public var description: String { code.map { "\($0): \(message)" } ?? message }

    public static let canceledCode = "57014"
}

/// Avisos (NOTICE, WARNING) que o servidor manda durante um comando.
final class NoticeBox: @unchecked Sendable {
    var items: [String] = []
}

/// Uma conexão libpq. Cada conexão tem a sua fila: os comandos rodam fora da thread principal,
/// um de cada vez, e `cancel()` pode ser chamado de qualquer lugar enquanto um comando espera.
public final class PGConnection: @unchecked Sendable {
    private let conn: OpaquePointer
    private let queue: DispatchQueue
    private let notices = NoticeBox()
    private let cancelHandle: OpaquePointer?
    public let backendPID: Int32

    public init(socketDirectory: String, port: Int, database: String, user: String = "postgres", applicationName: String = "SQL a fundo") throws {
        let keys = ["host", "port", "dbname", "user", "application_name", "options", "client_encoding"]
        let values = [socketDirectory, String(port), database, user, applicationName, "-c TimeZone=America/Sao_Paulo", "UTF8"]
        let c: OpaquePointer? = withCStrings(keys) { k in withCStrings(values) { v in PQconnectdbParams(k, v, 0) } }
        guard let c else { throw PGError(message: "Sem memória para abrir a conexão.") }
        guard PQstatus(c) == CONNECTION_OK else {
            let message = String(cString: PQerrorMessage(c)).trimmingCharacters(in: .whitespacesAndNewlines)
            PQfinish(c)
            throw PGError(code: "08001", message: message)
        }
        conn = c
        queue = DispatchQueue(label: "pg.\(database).\(PQbackendPID(c))")
        backendPID = PQbackendPID(c)
        cancelHandle = PQgetCancel(c)
        let box = Unmanaged.passUnretained(notices).toOpaque()
        PQsetNoticeProcessor(c, { ctx, message in
            guard let ctx, let message else { return }
            let box = Unmanaged<NoticeBox>.fromOpaque(ctx).takeUnretainedValue()
            box.items.append(String(cString: message).trimmingCharacters(in: .whitespacesAndNewlines))
        }, box)
    }

    deinit {
        if let cancelHandle { PQfreeCancel(cancelHandle) }
        PQfinish(conn)
    }

    /// Roda um comando (ou vários separados por `;`, devolvendo o último resultado).
    @discardableResult
    public func exec(_ sql: String) async throws -> PGResult {
        try await execWithNotices(sql).result
    }

    public func execWithNotices(_ sql: String) async throws -> (result: PGResult, notices: [String]) {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.execNow(sql) })
            }
        }
    }

    /// Roda `body` na fila da conexão, sem nada intercalado: é como um script inteiro (BEGIN …
    /// ROLLBACK) fica isolado de outro que alguém peça na mesma conexão.
    public func perform<T: Sendable>(_ body: @escaping @Sendable (PGConnection) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try body(self) })
            }
        }
    }

    /// Versão bloqueante, para quem já está na fila da conexão (dentro de `perform`).
    @discardableResult
    public func execNow(_ sql: String) throws -> (result: PGResult, notices: [String]) {
        notices.items.removeAll()
        guard let res = PQexec(conn, sql) else {
            throw PGError(code: "08006", message: String(cString: PQerrorMessage(conn)).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        defer { PQclear(res) }
        let seen = notices.items
        switch PQresultStatus(res) {
        case PGRES_TUPLES_OK, PGRES_COMMAND_OK, PGRES_EMPTY_QUERY, PGRES_SINGLE_TUPLE:
            return (Self.read(res), seen)
        case PGRES_COPY_IN, PGRES_COPY_OUT, PGRES_COPY_BOTH:
            // COPY FROM STDIN / TO STDOUT precisa de um cliente como o psql; aqui encerramos a cópia.
            PQputCopyEnd(conn, "COPY por STDIN/STDOUT não é suportado neste app")
            while let r = PQgetResult(conn) { PQclear(r) }
            throw PGError(code: "0A000", message: "COPY … FROM STDIN e TO STDOUT só funcionam num cliente como o psql. Use COPY com um arquivo ou INSERT.")
        default:
            throw Self.error(res)
        }
    }

    /// Pede ao servidor para interromper o comando em andamento (vira o erro 57014).
    public func cancel() {
        guard let cancelHandle else { return }
        var buffer = [CChar](repeating: 0, count: 256)
        _ = PQcancel(cancelHandle, &buffer, Int32(buffer.count))
    }

    public var isAlive: Bool { PQstatus(conn) == CONNECTION_OK }

    private static func read(_ res: OpaquePointer) -> PGResult {
        let nf = Int(PQnfields(res)), nr = Int(PQntuples(res))
        var fields: [PGField] = []
        fields.reserveCapacity(nf)
        for f in 0..<nf {
            fields.append(PGField(name: String(cString: PQfname(res, Int32(f))), type: UInt32(PQftype(res, Int32(f)))))
        }
        var rows: [[String?]] = []
        rows.reserveCapacity(nr)
        for r in 0..<nr {
            var row: [String?] = []
            row.reserveCapacity(nf)
            for f in 0..<nf {
                if PQgetisnull(res, Int32(r), Int32(f)) == 1 { row.append(nil) }
                else { row.append(String(cString: PQgetvalue(res, Int32(r), Int32(f)))) }
            }
            rows.append(row)
        }
        let command = String(cString: PQcmdStatus(res))
        let tuples = String(cString: PQcmdTuples(res))
        return PGResult(fields: fields, rows: rows, command: command, affected: Int(tuples))
    }

    private static func error(_ res: OpaquePointer) -> PGError {
        func field(_ code: Character) -> String? {
            guard let p = PQresultErrorField(res, Int32(code.asciiValue!)) else { return nil }
            return String(cString: p)
        }
        let message = field("M") ?? String(cString: PQresultErrorMessage(res)).trimmingCharacters(in: .whitespacesAndNewlines)
        return PGError(code: field("C"), message: message, detail: field("D"), hint: field("H"), position: field("P").flatMap { Int($0) })
    }
}

private func withCStrings<R>(_ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>) -> R) -> R {
    var cStrings = strings.map { strdup($0) }
    defer { cStrings.forEach { free($0) } }
    cStrings.append(nil)
    return cStrings.map { UnsafePointer($0) }.withUnsafeBufferPointer { body($0.baseAddress!) }
}
