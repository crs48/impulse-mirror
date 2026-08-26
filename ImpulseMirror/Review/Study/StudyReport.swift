import Foundation

/// The rendered report document — the Swift shape of
/// `Packs/Schemas/report.schema.json`. The renderer emits every canonical
/// section key exactly once, in canonical order, with `hidden` flags; a
/// hidden section carries no blocks, chips, or data (it collapses into the
/// meta `hidden_note` line). Encoded with `.sortedKeys + .prettyPrinted`
/// this is the golden-testable artifact (byte-stable across renders).
struct StudyReport: Codable, Equatable {
    var schema: Int
    var meta: Meta
    var sections: [Section]

    struct Meta: Codable, Equatable {
        var packID: String
        var appName: String
        var weekIndex: Int
        var dateRange: String
        /// The week's first calendar day ("2026-08-17") so the day axis
        /// knows which weekday day 0 is — studies start any day (WP7
        /// flag 1, amended after Wave 2). Optional: absent in pre-amendment
        /// documents, which were all Monday-start fixtures.
        var startsOn: String?
        /// The single quiet line for collapsed sections; absent when
        /// nothing is hidden.
        var hiddenNote: String?

        enum CodingKeys: String, CodingKey {
            case packID = "pack_id", appName = "app_name"
            case weekIndex = "week_index", dateRange = "date_range"
            case startsOn = "starts_on", hiddenNote = "hidden_note"
        }
    }

    struct Section: Codable, Equatable {
        var key: SectionKey
        var hidden: Bool
        var blocks: [Block]?
        var chips: [Chip]?
        var data: JSONValue?
    }

    struct Block: Codable, Equatable {
        enum Kind: String, Codable, Equatable {
            case stat, chrome
        }
        var templateID: String
        var kind: Kind
        /// The rendered sentence. An unfilled slot killed it before it got
        /// here (slot-or-die); text containing "{" is a lint failure.
        var text: String
        /// The values that filled the template — kept for goldens and delta.
        var slots: [String: String]?

        enum CodingKeys: String, CodingKey {
            case templateID = "template_id", kind, text, slots
        }
    }

    struct Chip: Codable, Equatable {
        /// Lowercased UUID string, matching the week instance's key form.
        var reflectionID: String
        /// Verbatim. Never paraphrased, never trimmed mid-word.
        var text: String
        /// "Fri 10:42 PM · Feeling alone" — timestamp plus taxonomy label
        /// (label omitted when the reflection is unclassified: it never
        /// enters a sentence, captions included).
        var caption: String?

        enum CodingKeys: String, CodingKey {
            case reflectionID = "reflection_id", text, caption
        }
    }
}

// MARK: - Free-form section data

/// The `data` payloads (charts, lists) the report view renders directly.
/// JSON-shaped by design — the schema deliberately leaves them free-form
/// and names the renderer as their contract, so the golden files pin them.
indirect enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "not a JSON value"))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

// MARK: - Templates

/// The frozen sentence templates (`Packs/Templates/templates.json`) — the
/// ONLY sentences a report may ship (0078). Loaded from data so the pure
/// layer stays file-system-free: tests feed it the repo file via
/// `#filePath`; the app will feed it the bundled resource when the report
/// UI lands (WP7).
struct StudyTemplates {
    struct Template: Codable, Equatable {
        var id: String
        var section: String
        var kind: StudyReport.Block.Kind
        var text: String
        var slots: [String]
    }

    let byID: [String: Template]

    init(data: Data) throws {
        struct File: Codable {
            var version: Int
            var templates: [StudyTemplates.Template]
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        byID = Dictionary(uniqueKeysWithValues: file.templates.map { ($0.id, $0) })
    }

    /// Slot-or-die (0078): fill every declared slot or produce nothing. An
    /// unknown template id, a missing slot value, or a `{token}` in the
    /// template that is not a declared slot returns nil — the block is
    /// omitted, never padded. Substitution is single-pass over the template
    /// text, so a slot VALUE containing braces is never re-scanned (it flows
    /// through verbatim, where `StudyLint`'s brace rule catches it). The
    /// recorded `slots` dictionary keeps only the declared slots, so goldens
    /// stay minimal.
    func fill(_ id: String, _ slots: [String: String]) -> StudyReport.Block? {
        guard let template = byID[id] else { return nil }
        var used: [String: String] = [:]
        for name in template.slots {
            guard let value = slots[name] else { return nil }
            used[name] = value
        }
        var out = ""
        var rest = Substring(template.text)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else { return nil }
            let name = String(rest[rest.index(after: open)..<close])
            guard let value = used[name] else { return nil }
            out += value
            rest = rest[rest.index(after: close)...]
        }
        out += rest
        return StudyReport.Block(templateID: id, kind: template.kind, text: out,
                                 slots: used.isEmpty ? nil : used)
    }
}
