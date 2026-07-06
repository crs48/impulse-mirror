import Foundation

/// A tiny, zero-dependency YAML reader for the **dialogue subset** (0027) — enough to
/// author trees in readable `.dialogue.yaml` without pulling in a package. Shared by
/// the `dialogue-gen` codegen tool (build time) and the DEBUG playground (runtime), so
/// there is exactly **one** parser and it can't drift.
///
/// Supported (by design, to stay small and correct):
/// - block mappings (`key: value`, 2-space indent) and block sequences (`- item`);
/// - **single-line** sequence items only — a scalar or a flow collection
///   (`- "text"`, `- { label: "x", goTo: y }`); no `- key:` block-maps-in-sequences;
/// - flow collections `[a, b]` and `{ k: v, k: v }`;
/// - scalars: plain, `"double"` / `'single'` quoted, ints, doubles, `true`/`false`,
///   `null` / `~`;
/// - `#` comments and blank lines.
///
/// Anything richer (block scalars `|`/`>`, anchors, multi-doc) is intentionally out —
/// the schema keeps every prompt on one quoted line.
enum YAMLValue: Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null
    case array([YAMLValue])
    case map([(String, YAMLValue)])

    static func == (l: YAMLValue, r: YAMLValue) -> Bool {
        switch (l, r) {
        case let (.string(a), .string(b)): return a == b
        case let (.int(a), .int(b)):       return a == b
        case let (.double(a), .double(b)): return a == b
        case let (.bool(a), .bool(b)):     return a == b
        case (.null, .null):               return true
        case let (.array(a), .array(b)):   return a == b
        case let (.map(a), .map(b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: return false
        }
    }

    // Convenience accessors used by the mappers.
    var string: String? { if case let .string(s) = self { return s }; return nil }
    var double: Double? {
        switch self { case let .double(d): return d; case let .int(i): return Double(i); default: return nil }
    }
    var array: [YAMLValue]? { if case let .array(a) = self { return a }; return nil }
    subscript(_ key: String) -> YAMLValue? {
        if case let .map(m) = self { return m.first { $0.0 == key }?.1 }
        return nil
    }
    /// Ordered keys (preserves file order — needed for deterministic codegen).
    var mapKeys: [String] { if case let .map(m) = self { return m.map(\.0) }; return [] }
}

enum YAMLError: Error, CustomStringConvertible {
    case syntax(String)
    var description: String { if case let .syntax(s) = self { return "YAML syntax: \(s)" }; return "YAML error" }
}

enum YAMLLite {

    /// Parse a whole document into a `YAMLValue` (a mapping at the top for our schema).
    static func parse(_ text: String) throws -> YAMLValue {
        let lines = try normalize(text)
        var cursor = 0
        let value = try parseBlock(lines, &cursor, indent: lines.first?.indent ?? 0)
        return value
    }

    // MARK: line model

    private struct Line { let indent: Int; let content: String }

    /// Strip blanks + comments, compute indentation. Rejects tabs (YAML forbids them).
    private static func normalize(_ text: String) throws -> [Line] {
        var out: [Line] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if raw.contains("\t") && raw.prefix(while: { $0 == " " || $0 == "\t" }).contains("\t") {
                throw YAMLError.syntax("tabs are not allowed for indentation")
            }
            let stripped = stripComment(String(raw))
            if stripped.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let indent = stripped.prefix { $0 == " " }.count
            out.append(Line(indent: indent, content: String(stripped.dropFirst(indent))))
        }
        return out
    }

    /// Remove a trailing `# comment` when the `#` is outside quotes.
    private static func stripComment(_ s: String) -> String {
        var inS = false, inD = false
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "'" && !inD { inS.toggle() }
            else if c == "\"" && !inS { inD.toggle() }
            else if c == "#" && !inS && !inD {
                // Only a comment if preceded by whitespace or at line start.
                if i == 0 || chars[i - 1] == " " { return String(chars[0..<i]) }
            }
            i += 1
        }
        return s
    }

    // MARK: block parsing

    private static func parseBlock(_ lines: [Line], _ cursor: inout Int, indent: Int) throws -> YAMLValue {
        guard cursor < lines.count else { return .null }
        if lines[cursor].content.hasPrefix("- ") || lines[cursor].content == "-" {
            return try parseSequence(lines, &cursor, indent: indent)
        }
        return try parseMapping(lines, &cursor, indent: indent)
    }

    private static func parseMapping(_ lines: [Line], _ cursor: inout Int, indent: Int) throws -> YAMLValue {
        var entries: [(String, YAMLValue)] = []
        while cursor < lines.count, lines[cursor].indent == indent,
              !lines[cursor].content.hasPrefix("- ") {
            let line = lines[cursor]
            guard let colon = topLevelColon(line.content) else {
                throw YAMLError.syntax("expected 'key:' in \"\(line.content)\"")
            }
            let key = unquoteKey(String(line.content[..<colon]).trimmingCharacters(in: .whitespaces))
            let rest = String(line.content[line.content.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            cursor += 1
            if rest.isEmpty {
                // nested block at a deeper indent (or an empty value at EOF).
                if cursor < lines.count, lines[cursor].indent > indent {
                    let child = try parseBlock(lines, &cursor, indent: lines[cursor].indent)
                    entries.append((key, child))
                } else {
                    entries.append((key, .null))
                }
            } else {
                entries.append((key, try parseInline(rest)))
            }
        }
        return .map(entries)
    }

    private static func parseSequence(_ lines: [Line], _ cursor: inout Int, indent: Int) throws -> YAMLValue {
        var items: [YAMLValue] = []
        while cursor < lines.count, lines[cursor].indent == indent,
              lines[cursor].content.hasPrefix("- ") || lines[cursor].content == "-" {
            let content = lines[cursor].content == "-" ? ""
                : String(lines[cursor].content.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            cursor += 1
            items.append(content.isEmpty ? .null : try parseInline(content))
        }
        return .array(items)
    }

    /// The index of the first top-level `:` followed by end/space (outside quotes/flow).
    private static func topLevelColon(_ s: String) -> String.Index? {
        var inS = false, inD = false, depth = 0
        var idx = s.startIndex
        while idx < s.endIndex {
            let c = s[idx]
            if c == "'" && !inD { inS.toggle() }
            else if c == "\"" && !inS { inD.toggle() }
            else if !inS && !inD {
                if c == "[" || c == "{" { depth += 1 }
                else if c == "]" || c == "}" { depth -= 1 }
                else if c == ":" && depth == 0 {
                    let next = s.index(after: idx)
                    if next == s.endIndex || s[next] == " " { return idx }
                }
            }
            idx = s.index(after: idx)
        }
        return nil
    }

    // MARK: inline (scalar + flow) parsing

    private static func parseInline(_ s: String) throws -> YAMLValue {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("[") || t.hasPrefix("{") {
            var i = 0
            let (v, _) = try parseFlow(Array(t), &i)
            return v
        }
        return scalar(t)
    }

    /// Recursive-descent flow scanner over `chars`, advancing `i`. Handles `[...]`,
    /// `{...}`, quoted/plain scalars, commas and colons.
    private static func parseFlow(_ chars: [Character], _ i: inout Int) throws -> (YAMLValue, Void) {
        skipSpaces(chars, &i)
        guard i < chars.count else { throw YAMLError.syntax("unexpected end of flow") }
        if chars[i] == "[" {
            i += 1
            var items: [YAMLValue] = []
            skipSpaces(chars, &i)
            while i < chars.count, chars[i] != "]" {
                let (v, _) = try parseFlow(chars, &i)
                items.append(v)
                skipSpaces(chars, &i)
                if i < chars.count, chars[i] == "," { i += 1; skipSpaces(chars, &i) }
            }
            guard i < chars.count else { throw YAMLError.syntax("unterminated [") }
            i += 1 // consume ]
            return (.array(items), ())
        }
        if chars[i] == "{" {
            i += 1
            var entries: [(String, YAMLValue)] = []
            skipSpaces(chars, &i)
            while i < chars.count, chars[i] != "}" {
                let keyTok = try readFlowToken(chars, &i, stopAtColon: true)
                skipSpaces(chars, &i)
                guard i < chars.count, chars[i] == ":" else { throw YAMLError.syntax("expected ':' in flow map") }
                i += 1
                skipSpaces(chars, &i)
                let (val, _) = try parseFlow(chars, &i)
                entries.append((unquoteKey(keyTok), val))
                skipSpaces(chars, &i)
                if i < chars.count, chars[i] == "," { i += 1; skipSpaces(chars, &i) }
            }
            guard i < chars.count else { throw YAMLError.syntax("unterminated {") }
            i += 1 // consume }
            return (.map(entries), ())
        }
        // a bare scalar within flow (stop at , ] })
        let tok = try readFlowToken(chars, &i, stopAtColon: false)
        return (scalar(tok), ())
    }

    private static func readFlowToken(_ chars: [Character], _ i: inout Int, stopAtColon: Bool) throws -> String {
        skipSpaces(chars, &i)
        guard i < chars.count else { return "" }
        if chars[i] == "\"" || chars[i] == "'" {
            let quote = chars[i]; i += 1
            var out = ""
            while i < chars.count {
                let c = chars[i]
                if c == "\\" && quote == "\"" && i + 1 < chars.count {
                    out.append(unescapeChar(chars[i + 1])); i += 2; continue
                }
                if c == quote {
                    if quote == "'" && i + 1 < chars.count && chars[i + 1] == "'" { out.append("'"); i += 2; continue }
                    i += 1; return "\"" + out + "\""   // mark as quoted so scalar() treats as string
                }
                out.append(c); i += 1
            }
            throw YAMLError.syntax("unterminated quote in flow")
        }
        var out = ""
        while i < chars.count {
            let c = chars[i]
            if c == "," || c == "]" || c == "}" { break }
            if stopAtColon && c == ":" { break }
            out.append(c); i += 1
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static func skipSpaces(_ chars: [Character], _ i: inout Int) {
        while i < chars.count, chars[i] == " " { i += 1 }
    }

    private static func unescapeChar(_ c: Character) -> Character {
        switch c { case "n": return "\n"; case "t": return "\t"; case "\"": return "\""
        case "\\": return "\\"; default: return c }
    }

    // MARK: scalars

    private static func scalar(_ raw: String) -> YAMLValue {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("\"") && t.hasSuffix("\"") && t.count >= 2 {
            return .string(unescapeDouble(String(t.dropFirst().dropLast())))
        }
        if t.hasPrefix("'") && t.hasSuffix("'") && t.count >= 2 {
            return .string(String(t.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'"))
        }
        switch t {
        case "null", "~", "": return .null
        case "true", "True":  return .bool(true)
        case "false", "False": return .bool(false)
        default: break
        }
        if let i = Int(t) { return .int(i) }
        if let d = Double(t) { return .double(d) }
        return .string(t)
    }

    private static func unescapeDouble(_ s: String) -> String {
        var out = ""; var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "\\", s.index(after: i) < s.endIndex {
                out.append(unescapeChar(s[s.index(after: i)])); i = s.index(i, offsetBy: 2); continue
            }
            out.append(c); i = s.index(after: i)
        }
        return out
    }

    private static func unquoteKey(_ k: String) -> String {
        if k.hasPrefix("\"") && k.hasSuffix("\"") && k.count >= 2 { return unescapeDouble(String(k.dropFirst().dropLast())) }
        if k.hasPrefix("'") && k.hasSuffix("'") && k.count >= 2 { return String(k.dropFirst().dropLast()) }
        return k
    }
}
