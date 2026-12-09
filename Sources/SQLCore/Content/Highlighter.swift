import Foundation

public enum HighlightKind: Sendable, Hashable {
    case keyword, type, function, string, number, comment, op, punctuation, identifier, parameter
}

public struct HighlightSpan: Sendable, Hashable {
    /// Faixa em unidades UTF-16, como o NSString conta.
    public let range: NSRange
    public let kind: HighlightKind
}

/// Realce léxico de SQL (dialeto do PostgreSQL), lendo o texto inteiro uma vez.
public enum Highlighter {
    static let keywords: Set<String> = Set("""
        select from where and or not in is null as on join inner left right full outer cross natural using group by
        order having limit offset fetch first next rows row only distinct all union intersect except with recursive
        insert into values update set delete returning create table index view materialized drop alter add column
        constraint primary key foreign references unique check default cascade restrict if exists begin commit rollback
        savepoint release transaction isolation level read committed repeatable serializable uncommitted start end case
        when then else asc desc nulls last between like ilike similar to any some lateral over partition window range
        groups preceding following unbounded current filter within explain analyze verbose buffers format costs timing
        vacuum full truncate copy grant revoke role user schema sequence function procedure returns language trigger
        before after for each execute do declare plpgsql return raise notice exception perform loop while exit continue
        conflict nothing merge matched lock share mode nowait skip locked of temp temporary unlogged generated always
        identity stored deferrable initially deferred immediate concurrently include tablespace collate escape true false
        unknown extension enable disable replace show reset analyse cluster reindex comment no action call atomic
        exclude gist gin btree hash brin brin spgist tablesample system bernoulli ties array
        """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    static let types: Set<String> = Set("""
        int integer int2 int4 int8 smallint bigint serial bigserial numeric decimal real double precision float float4 float8
        text varchar char character varying boolean bool date time timestamp timestamptz interval zone uuid json jsonb
        bytea money inet cidr tsvector tsquery xml oid regclass regtype int4range int8range numrange tsrange tstzrange
        daterange ltree hstore citext bit record void name xid xid8 tid
        """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    public static func sql(_ text: String) -> [HighlightSpan] {
        let u = Array(text.utf16)
        let n = u.count
        var spans: [HighlightSpan] = []
        var i = 0
        func add(_ s: Int, _ e: Int, _ k: HighlightKind) { spans.append(HighlightSpan(range: NSRange(location: s, length: e - s), kind: k)) }
        func at(_ k: Int) -> UInt16 { k < n ? u[k] : 0 }
        func isAlpha(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c >= 0xC0 }
        func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }

        while i < n {
            let c = u[i], s = i
            if c == 45, at(i + 1) == 45 { // --
                while i < n, u[i] != 10 { i += 1 }
                add(s, i, .comment); continue
            }
            if c == 47, at(i + 1) == 42 { // /* */
                i += 2
                while i < n, !(u[i] == 42 && at(i + 1) == 47) { i += 1 }
                i = min(n, i + 2)
                add(s, i, .comment); continue
            }
            if c == 39 { // '…'
                i += 1
                while i < n { if u[i] == 39 { if at(i + 1) == 39 { i += 2; continue }; i += 1; break }; i += 1 }
                add(s, i, .string); continue
            }
            if c == 36 { // $tag$ … $tag$ e $1
                if isDigit(at(i + 1)) {
                    i += 1
                    while i < n, isDigit(u[i]) { i += 1 }
                    add(s, i, .parameter); continue
                }
                var j = i + 1
                while j < n, isAlpha(u[j]) || isDigit(u[j]) { j += 1 }
                if at(j) == 36 {
                    let tag = Array(u[i...j])
                    var k = j + 1
                    while k + tag.count <= n, Array(u[k..<(k + tag.count)]) != tag { k += 1 }
                    i = min(n, k + tag.count)
                    add(s, i, .string); continue
                }
            }
            if c == 34 { // "identificador"
                i += 1
                while i < n, u[i] != 34 { i += 1 }
                i = min(n, i + 1)
                add(s, i, .identifier); continue
            }
            if isDigit(c) || (c == 46 && isDigit(at(i + 1))) {
                while i < n, isDigit(u[i]) || u[i] == 46 || u[i] == 101 || u[i] == 69 { i += 1 }
                add(s, i, .number); continue
            }
            if isAlpha(c) {
                while i < n, isAlpha(u[i]) || isDigit(u[i]) || u[i] == 36 { i += 1 }
                let word = String(utf16CodeUnits: Array(u[s..<i]), count: i - s).lowercased()
                if word.count == 1, (word == "e" || word == "x" || word == "b"), at(i) == 39 { continue } // E'…'
                if keywords.contains(word) { add(s, i, .keyword) }
                else if types.contains(word) { add(s, i, .type) }
                else {
                    var j = i
                    while j < n, u[j] == 32 { j += 1 }
                    if at(j) == 40 { add(s, i, .function) }
                }
                continue
            }
            if "=<>!+-*/%|&~^@#:".utf16.contains(c) {
                while i < n, "=<>!+-*/%|&~^@#:".utf16.contains(u[i]) { i += 1 }
                add(s, i, .op); continue
            }
            if "(),;.[]".utf16.contains(c) { i += 1; add(s, i, .punctuation); continue }
            i += 1
        }
        return spans
    }
}
