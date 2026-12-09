import Foundation

/// Um comando do script: o texto sem comentários nas pontas e onde ele começa (em caracteres
/// UTF-16, para casar com NSString e com o editor).
public struct Statement: Hashable, Sendable {
    public let text: String
    public let start: Int
    public let end: Int
}

/// Divisão em comandos e a classificação que o executor precisa. Porta fiel do núcleo do
/// Playground de SQL: respeita aspas, E'…', identificadores com aspas, dollar quotes,
/// comentários aninhados e BEGIN ATOMIC … END.
public enum SQLText {
    public static func split(_ sql: String) -> [Statement] {
        let s = Array(sql.utf16)
        let n = s.count
        var out: [Statement] = []
        var i = 0, start = 0, atomic = 0, caseDepth = 0

        func ch(_ k: Int) -> UInt16 { k >= 0 && k < n ? s[k] : 0 }
        func isWordStart(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 }
        func isWord(_ c: UInt16) -> Bool { isWordStart(c) || (c >= 48 && c <= 57) }

        func push(_ end: Int) {
            let raw = String(utf16CodeUnits: Array(s[start..<end]), count: end - start)
            let text = stripEdges(raw)
            guard !text.isEmpty else { return }
            out.append(Statement(text: text, start: start + leadingSkip(raw), end: end))
        }

        while i < n {
            let c = s[i], d = ch(i + 1)
            if c == 45, d == 45 { while i < n, s[i] != 10 { i += 1 }; continue } // --
            if c == 47, d == 42 { // /*
                var depth = 1
                i += 2
                while i < n, depth > 0 {
                    if s[i] == 47, ch(i + 1) == 42 { depth += 1; i += 2 }
                    else if s[i] == 42, ch(i + 1) == 47 { depth -= 1; i += 2 }
                    else { i += 1 }
                }
                continue
            }
            if c == 39 { // '
                let prev = ch(i - 1)
                let escaped = (prev == 69 || prev == 101) && !isWord(ch(i - 2))
                i += 1
                while i < n {
                    if escaped, s[i] == 92 { i += 2; continue }
                    if s[i] == 39 { if ch(i + 1) == 39 { i += 2; continue }; i += 1; break }
                    i += 1
                }
                continue
            }
            if c == 34 { // "
                i += 1
                while i < n { if s[i] == 34 { if ch(i + 1) == 34 { i += 2; continue }; i += 1; break }; i += 1 }
                continue
            }
            if c == 36, !isWord(ch(i - 1)) { // $tag$
                var j = i + 1
                if isWordStart(ch(j)) { while j < n, isWord(s[j]) { j += 1 } }
                if ch(j) == 36 {
                    let tag = Array(s[i...j])
                    var k = j + 1
                    var found = -1
                    while k + tag.count <= n {
                        if s[k] == 36, Array(s[k..<(k + tag.count)]) == tag { found = k; break }
                        k += 1
                    }
                    i = found == -1 ? n : found + tag.count
                    continue
                }
            }
            if isWordStart(c), !isWord(ch(i - 1)), ch(i - 1) != 36 {
                var j = i
                while j < n, isWord(s[j]) || s[j] == 36 { j += 1 }
                let w = String(utf16CodeUnits: Array(s[i..<j]), count: j - i).lowercased()
                if w == "begin" {
                    var k = j
                    while k < n, s[k] == 32 || s[k] == 10 || s[k] == 9 || s[k] == 13 { k += 1 }
                    if k > j, k + 6 <= n, String(utf16CodeUnits: Array(s[k..<(k + 6)]), count: 6).lowercased() == "atomic", !isWord(ch(k + 6)) {
                        atomic += 1
                    }
                } else if atomic > 0, w == "case" {
                    caseDepth += 1
                } else if atomic > 0, w == "end" {
                    if caseDepth > 0 { caseDepth -= 1 } else { atomic -= 1 }
                }
                i = j
                continue
            }
            if c == 59, atomic == 0 { push(i); i += 1; start = i; continue }
            i += 1
        }
        push(n)
        return out
    }

    /// Quantas unidades UTF-16 do começo de `raw` foram cortadas por `stripEdges`.
    private static func leadingSkip(_ raw: String) -> Int {
        var t = raw
        var skipped = 0
        while true {
            let before = t
            let trimmed = t.drop { $0.isWhitespace }
            skipped += t.utf16.count - String(trimmed).utf16.count
            t = String(trimmed)
            if t.hasPrefix("--") {
                let line = t.firstIndex(of: "\n").map { t.index(after: $0) } ?? t.endIndex
                skipped += t[..<line].utf16.count
                t = String(t[line...])
            } else if t.hasPrefix("/*") {
                let close = t.range(of: "*/")?.upperBound ?? t.endIndex
                skipped += t[..<close].utf16.count
                t = String(t[close...])
            }
            if t == before { break }
        }
        return skipped
    }

    /// Tira espaços e comentários das pontas.
    public static func stripEdges(_ s: String) -> String {
        var t = Substring(s)
        while true {
            let before = t
            t = t.drop { $0.isWhitespace }
            if t.hasPrefix("--") {
                if let k = t.firstIndex(of: "\n") { t = t[t.index(after: k)...] } else { t = "" }
            } else if t.hasPrefix("/*") {
                if let r = t.range(of: "*/") { t = t[r.upperBound...] } else { t = "" }
            }
            if t == before { break }
        }
        while let last = t.last, last.isWhitespace { t = t.dropLast() }
        return String(t)
    }

    /// As primeiras palavras do comando, em maiúsculas ("SELECT", "CREATE INDEX").
    public static func leadingWords(_ text: String, count: Int = 3) -> String {
        let t = text.drop { $0.isWhitespace || $0 == "(" }
        return t.split(whereSeparator: { $0.isWhitespace }).prefix(count).joined(separator: " ").uppercased()
    }

    private static let txStart = try! NSRegularExpression(pattern: #"^(BEGIN|START\s+TRANSACTION)\b"#, options: .caseInsensitive)
    private static let txEnd = try! NSRegularExpression(pattern: #"^(COMMIT|END|ABORT|ROLLBACK(?!\s+TO\b)|PREPARE\s+TRANSACTION|COMMIT\s+PREPARED|ROLLBACK\s+PREPARED)\b"#, options: .caseInsensitive)
    private static let noTx: [NSRegularExpression] = [
        #"^VACUUM\b"#, #"^CREATE\s+(UNIQUE\s+)?INDEX\s+CONCURRENTLY\b"#, #"^DROP\s+INDEX\s+CONCURRENTLY\b"#,
        #"^REINDEX\b[\s\S]*\bCONCURRENTLY\b"#, #"^(CREATE|DROP)\s+DATABASE\b"#, #"^ALTER\s+SYSTEM\b"#, #"^CALL\b"#,
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    private static let queryish = try! NSRegularExpression(pattern: #"^(WITH|SELECT|VALUES|TABLE|\()"#, options: .caseInsensitive)
    private static let explainable = try! NSRegularExpression(pattern: #"^(WITH|SELECT|VALUES|TABLE)\b"#, options: .caseInsensitive)

    private static func matches(_ re: NSRegularExpression, _ text: String) -> Bool {
        let t = String(text.drop { $0.isWhitespace })
        return re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }

    public static func isTxControl(_ text: String) -> Bool { matches(txStart, text) || matches(txEnd, text) }
    public static func needsNoTx(_ text: String) -> Bool { noTx.contains { matches($0, text) } }
    public static func isQueryish(_ text: String) -> Bool { matches(queryish, text) }
    public static func isExplainable(_ text: String) -> Bool { matches(explainable, text) }

    /// O script sem BEGIN/COMMIT/ROLLBACK, para rodar dentro da transação do executor.
    public static func stripTxControl(_ sql: String) -> String {
        let parts = split(sql)
        guard parts.contains(where: { isTxControl($0.text) }) else { return sql }
        return parts.filter { !isTxControl($0.text) }.map(\.text).joined(separator: ";\n")
    }

    /// Tira comentários, para os testes de padrão (forbid, armadilhas).
    public static func stripComments(_ s: String) -> String {
        s.replacingOccurrences(of: #"--[^\n]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
    }

    /// Linha e coluna (contando de 1) de um deslocamento UTF-16.
    public static func lineColumn(_ src: String, offset: Int) -> (line: Int, column: Int) {
        let ns = src as NSString
        let off = max(0, min(offset, ns.length))
        let prefix = ns.substring(to: off)
        let line = prefix.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let lastBreak = (prefix as NSString).range(of: "\n", options: .backwards)
        let col = lastBreak.location == NSNotFound ? off + 1 : off - lastBreak.location
        return (line, col)
    }
}
