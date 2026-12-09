import Foundation

/// Texto corrido com o pouco de marcação que os enunciados usam.
public enum RichInline: Hashable, Sendable {
    case text(String, bold: Bool, italic: Bool)
    case code(String)
    case link(String, url: String)
}

public enum RichBlock: Hashable, Sendable {
    case paragraph([RichInline])
    case code(String)
    case list([[RichInline]])
    case heading([RichInline], level: Int)
}

/// Lê o HTML dos artefatos (p, b, strong, i, em, code, pre, ul, ol, li, a, br, h2–h4) e
/// devolve blocos. Qualquer outra tag é ignorada e só o texto dela fica.
public enum RichText {
    public static func parse(_ html: String) -> [RichBlock] {
        var parser = Parser(html)
        return parser.run()
    }

    /// Só o texto, sem marcação: para rótulos e buscas.
    public static func plain(_ html: String) -> String {
        parse(html).map { block in
            switch block {
            case .paragraph(let runs), .heading(let runs, _): return plain(runs)
            case .code(let s): return s
            case .list(let items): return items.map(plain).joined(separator: "\n")
            }
        }.joined(separator: "\n\n")
    }

    static func plain(_ runs: [RichInline]) -> String {
        runs.map { run in
            switch run {
            case .text(let s, _, _), .code(let s), .link(let s, _): return s
            }
        }.joined()
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].firstIndex(of: ";"), s.distance(from: i, to: semi) <= 8 {
                let name = String(s[s.index(after: i)..<semi])
                if let ch = entity(name) {
                    out.append(ch)
                    i = s.index(after: semi)
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }

    private static func entity(_ name: String) -> Character? {
        switch name {
        case "lt": return "<"
        case "gt": return ">"
        case "amp": return "&"
        case "quot": return "\""
        case "apos", "#39": return "'"
        case "nbsp": return "\u{00A0}"
        case "rarr": return "→"
        case "larr": return "←"
        case "middot": return "·"
        case "hellip": return "…"
        case "mdash": return "—"
        case "ndash": return "–"
        case "times": return "×"
        default:
            if name.hasPrefix("#x"), let v = UInt32(name.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { return Character(u) }
            if name.hasPrefix("#"), let v = UInt32(name.dropFirst()), let u = Unicode.Scalar(v) { return Character(u) }
            return nil
        }
    }

    private struct Parser {
        let s: [Character]
        var i = 0
        var blocks: [RichBlock] = []
        var runs: [RichInline] = []
        var listItems: [[RichInline]]?
        var bold = 0, italic = 0, code = 0
        var linkHref: String?
        var pre: String?
        var heading: Int?

        init(_ html: String) { s = Array(html) }

        mutating func run() -> [RichBlock] {
            while i < s.count {
                if s[i] == "<", let end = s[i...].firstIndex(of: ">") {
                    tag(String(s[(i + 1)..<end]))
                    i = end + 1
                } else {
                    var j = i
                    while j < s.count, s[j] != "<" { j += 1 }
                    text(RichText.decodeEntities(String(s[i..<j])))
                    i = j
                }
            }
            flushParagraph()
            return blocks
        }

        mutating func text(_ t: String) {
            if pre != nil { pre! += t; return }
            if code > 0 { appendCode(t); return }
            // Espaços em branco do HTML colapsam como no navegador.
            var collapsed = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            if runs.isEmpty || endsWithSpace { collapsed = String(collapsed.drop { $0 == " " }) }
            guard !collapsed.isEmpty else { return }
            if let href = linkHref {
                runs.append(.link(collapsed, url: href))
            } else if case .text(let prev, let b, let it)? = runs.last, b == (bold > 0), it == (italic > 0) {
                runs[runs.count - 1] = .text(prev + collapsed, bold: b, italic: it)
            } else {
                runs.append(.text(collapsed, bold: bold > 0, italic: italic > 0))
            }
        }

        var endsWithSpace: Bool {
            if case .text(let prev, _, _)? = runs.last { return prev.hasSuffix(" ") || prev.hasSuffix("\n") }
            return false
        }

        mutating func appendCode(_ t: String) {
            if case .code(let prev)? = runs.last { runs[runs.count - 1] = .code(prev + t) }
            else { runs.append(.code(t)) }
        }

        mutating func tag(_ raw: String) {
            let closing = raw.hasPrefix("/")
            let body = closing ? String(raw.dropFirst()) : raw
            let name = body.prefix { $0.isLetter || $0.isNumber }.lowercased()
            if pre != nil, name != "pre" { return }
            switch name {
            case "p", "div":
                flushParagraph()
            case "br":
                if code > 0 { appendCode("\n") } else { runs.append(.text("\n", bold: false, italic: false)) }
            case "b", "strong":
                bold += closing ? -1 : 1
            case "i", "em":
                italic += closing ? -1 : 1
            case "code", "kbd":
                code += closing ? -1 : 1
                if !closing { runs.append(.code("")) }
            case "a":
                linkHref = closing ? nil : attribute("href", in: body)
            case "pre":
                if closing {
                    let text = (pre ?? "").trimmingCharacters(in: .newlines)
                    blocks.append(.code(text))
                    pre = nil
                } else {
                    flushParagraph()
                    pre = ""
                }
            case "ul", "ol":
                if closing {
                    flushListItem()
                    if let items = listItems, !items.isEmpty { blocks.append(.list(items)) }
                    listItems = nil
                } else {
                    flushParagraph()
                    listItems = []
                }
            case "li":
                flushListItem()
            case "h1", "h2", "h3", "h4", "h5":
                if closing {
                    let runs = trimmed(self.runs)
                    if !runs.isEmpty { blocks.append(.heading(runs, level: heading ?? 3)) }
                    self.runs = []
                    heading = nil
                } else {
                    flushParagraph()
                    heading = Int(String(name.dropFirst())) ?? 3
                }
            default:
                break
            }
            // Um <code> vazio que sobrou de uma abertura sem texto não vale nada.
            if closing, name == "code", case .code("")? = runs.last { runs.removeLast() }
        }

        mutating func flushListItem() {
            guard listItems != nil else { return }
            let item = trimmed(runs)
            if !item.isEmpty { listItems!.append(item) }
            runs = []
        }

        mutating func flushParagraph() {
            if listItems != nil { return }
            let item = trimmed(runs)
            if !item.isEmpty { blocks.append(.paragraph(item)) }
            runs = []
        }

        func trimmed(_ runs: [RichInline]) -> [RichInline] {
            var r = runs
            if case .text(let t, let b, let i)? = r.last {
                let t2 = t.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
                if t2.isEmpty { r.removeLast() } else { r[r.count - 1] = .text(t2, bold: b, italic: i) }
            }
            return r
        }

        func attribute(_ name: String, in tag: String) -> String? {
            let pattern = name + #"\s*=\s*"([^"]*)""#
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
                  let r = Range(m.range(at: 1), in: tag)
            else { return nil }
            return RichText.decodeEntities(String(tag[r]))
        }
    }
}
