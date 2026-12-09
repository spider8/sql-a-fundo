import Foundation
import Testing
@testable import SQLCore

@Suite struct StatementSplitTests {
    @Test func splitsOnSemicolonsOutsideQuotes() {
        let s = SQLText.split("SELECT 'a;b'; -- x;\nSELECT $$ ; $$;  /* ; */ SELECT \"c;d\"")
        #expect(s.map(\.text) == ["SELECT 'a;b'", "SELECT $$ ; $$", "SELECT \"c;d\""])
    }

    @Test func keepsBeginAtomicTogether() {
        let sql = "CREATE FUNCTION f() RETURNS int LANGUAGE sql BEGIN ATOMIC SELECT CASE WHEN true THEN 1 END; END; SELECT f();"
        #expect(SQLText.split(sql).count == 2)
    }

    @Test func startPointsAfterComments() {
        let sql = "-- comentário\n  SELECT 1;\nSELECT 2"
        let s = SQLText.split(sql)
        let ns = sql as NSString
        #expect(ns.substring(with: NSRange(location: s[0].start, length: 8)) == "SELECT 1")
        #expect(SQLText.lineColumn(sql, offset: s[1].start).line == 3)
    }

    @Test func escapedStrings() {
        #expect(SQLText.split("SELECT E'it\\'s; ok'; SELECT 2").count == 2)
    }

    @Test func transactionControl() {
        #expect(SQLText.isTxControl("BEGIN"))
        #expect(SQLText.isTxControl("  commit"))
        #expect(!SQLText.isTxControl("ROLLBACK TO SAVEPOINT a"))
        #expect(SQLText.needsNoTx("VACUUM ANALYZE t"))
        #expect(SQLText.stripTxControl("BEGIN; SELECT 1; COMMIT;") == "SELECT 1")
    }
}

@Suite struct CompareTests {
    let fields = [PGField(name: "id", type: 23), PGField(name: "nome", type: 25)]

    @Test func numbersCompareByValue() {
        #expect(ResultCompare.canon("10.50") == ResultCompare.canon("10.5"))
        #expect(ResultCompare.canon("t") == ResultCompare.canon("true"))
        #expect(ResultCompare.canon(nil) != ResultCompare.canon("NULL"))
    }

    @Test func detectsOrderAndContent() {
        let exp = PGResult(fields: fields, rows: [["1", "a"], ["2", "b"]])
        let swapped = PGResult(fields: fields, rows: [["2", "b"], ["1", "a"]])
        #expect(ResultCompare.compare(user: swapped, expected: exp, ordered: false).ok)
        #expect(ResultCompare.compare(user: swapped, expected: exp, ordered: true).kind == .order)
        let off = PGResult(fields: fields, rows: [["1", "a"], ["2", "x"]])
        let cmp = ResultCompare.compare(user: off, expected: exp)
        #expect(cmp.kind == .content)
        #expect(cmp.userCells[1] == [1])
        #expect(cmp.reason.contains("\"nome\""))
    }

    @Test func columnNames() {
        let exp = PGResult(fields: fields, rows: [])
        let other = PGResult(fields: [PGField(name: "id", type: 23), PGField(name: "name", type: 25)], rows: [])
        #expect(ResultCompare.compare(user: other, expected: exp).kind == .names)
        #expect(ResultCompare.compare(user: other, expected: exp, names: false).ok)
    }
}

@Suite struct ContentTests {
    let dir = ResourceLocator.directory

    @Test func guideLoads() throws {
        let g = try Guide.load(from: dir)
        #expect(g.chapters.count == 33)
        #expect(g.parts.count == 8)
        #expect(g.chapters.reduce(0) { $0 + $1.exercises.count } == 734)
        #expect(g.section(id: "c04-3")?.section.title.hasPrefix("WHERE") == true)
    }

    @Test func exercisesAndLabsLoad() throws {
        let book = try ExerciseBook.load(from: dir)
        #expect(book.exercises.count == 34)
        let labs = try LabRecording.loadAll(from: dir)
        #expect(labs.count == 31)
        let db = try DatabaseInfo.load(from: dir)
        #expect(db.storeTables.count == 8)
        // Todo trecho de manual citado por um exercício existe no guia.
        let g = try Guide.load(from: dir)
        for ex in book.exercises { for m in ex.manual { #expect(g.section(id: m) != nil, "\(ex.id): \(m)") } }
    }

    @Test func highlighter() {
        let spans = Highlighter.sql("SELECT count(*) FROM t WHERE x = 'a' -- c")
        #expect(spans.contains { $0.kind == .keyword })
        #expect(spans.contains { $0.kind == .function })
        #expect(spans.contains { $0.kind == .string })
        #expect(spans.last?.kind == .comment)
    }
}

@Suite struct ChapterSetupTests {
    @Test func bareAnalyzeStaysInsideTheChapter() {
        let setup = "CREATE TABLE t (id int);\nANALYZE t;\n-- tudo\nANALYZE;\nVACUUM ANALYZE t;"
        let s = StoreDatabase.statements(ofSetup: setup, schema: "c21")
        #expect(s.count == 4)
        #expect(s[1] == "ANALYZE t")
        #expect(s[2].contains("'c21'::regnamespace") && s[2].hasPrefix("DO $$"))
        #expect(s[3] == "VACUUM ANALYZE t")
        // O bloco DO tem ponto e vírgula dentro: continua um comando só ao ser dividido de novo.
        #expect(SQLText.split(s.joined(separator: ";\n")).count == 4)
    }
}
