import Foundation

/// The on-device pack loader (0083 WP5): family ⊕ overlay → the resolved pack
/// a study runs under. The Swift mirror of `lab/src/packs/resolve.ts` — same
/// merge law (overlay prompt wins, swaps replace by id, extras union,
/// `sharper_questions` overlay-over-family like `frame_line`), same slot-or-die
/// rule (a resolved string still carrying `{` is a thrown error, never shipped
/// text). `StudyPackLoaderTests` sync-checks this file against the lab
/// resolver's semantics using the gold pack, so the two cannot drift apart on
/// what a merge means.
///
/// Structural validation is NOT this file's job — `lab/tools/validate-packs.ts`
/// is the authoring gate, and packs reaching this code are assumed to have
/// passed it. Where the loader must still degrade (an unknown cluster id in
/// `sharper_questions`, say), it drops the entry rather than trapping: the
/// validator is the thing that should have refused it, and a report is owed
/// either way.
///
/// One latent rule, flagged rather than invented: the frozen pack schema
/// permits `sharper_questions` on FAMILIES only (overlays carry none today),
/// so "overlay-over-family" cannot fire yet. The loader implements it anyway —
/// whole-map override, exactly the `frame_line` precedent — so the day the
/// schema gains the overlay field is a schema amendment, not a loader change.

// MARK: - Raw pack files (the JSON shapes, snake_case pinned by hand)

/// A family pack as authored (`Packs/Families/<id>.json`). Explicit
/// `CodingKeys` on every type here, never `.convertFromSnakeCase`: that
/// strategy also rewrites DICTIONARY keys, and `sharper_questions` is keyed by
/// cluster ids like `close_friends` which must arrive verbatim.
struct FamilyPackFile: Decodable, Equatable {
    struct Report: Decodable, Equatable {
        var frameLine: String?
        enum CodingKeys: String, CodingKey { case frameLine = "frame_line" }
    }

    var kind: String
    var id: String
    var label: String
    var pickerSubtitlePattern: String
    var prompt: String
    var baselineQuestions: [StudyPack.BaselineQuestion]
    var taxonomyExtra: [String]
    var report: Report?
    var sharperQuestions: [String: String]?

    enum CodingKeys: String, CodingKey {
        case kind, id, label, prompt, report
        case pickerSubtitlePattern = "picker_subtitle_pattern"
        case baselineQuestions = "baseline_questions"
        case taxonomyExtra = "taxonomy_extra"
        case sharperQuestions = "sharper_questions"
    }
}

/// An app overlay as authored (`Packs/Apps/<id>.json`).
struct OverlayPackFile: Decodable, Equatable {
    struct Noun: Decodable, Equatable {
        var app: String
        var open: String?
        var session: String?
        var feed: String?
    }

    struct Swap: Decodable, Equatable {
        var replaces: String
        var question: StudyPack.BaselineQuestion
    }

    var kind: String
    var id: String
    var family: String
    var noun: Noun
    var pickerSubtitle: String
    var prompt: String?
    var baselineSwaps: [Swap]?
    var taxonomyExtra: [String]?
    var featured: Bool?
    var report: FamilyPackFile.Report?
    /// Not in the frozen overlay schema today (see the header) — decoded so
    /// the overlay-over-family rule is real code, not a comment.
    var sharperQuestions: [String: String]?

    enum CodingKeys: String, CodingKey {
        case kind, id, family, noun, prompt, featured, report
        case pickerSubtitle = "picker_subtitle"
        case baselineSwaps = "baseline_swaps"
        case taxonomyExtra = "taxonomy_extra"
        case sharperQuestions = "sharper_questions"
    }
}

// MARK: - The resolved pack

/// What a study actually runs under — `resolve.ts`'s `ResolvedPack`, in Swift.
struct StudyPack: Equatable {
    struct BaselineQuestion: Codable, Equatable {
        var id: String
        var text: String
    }

    struct Noun: Equatable {
        var app: String
        var open: String
        var session: String
        var feed: String
    }

    enum Source: String, Equatable {
        case overlay
        case familyDefault = "family_default"
    }

    /// The overlay id, or `<family>_default` for the no-overlay path.
    var packId: String
    var family: StudyFamily
    var label: String
    var noun: Noun
    var pickerSubtitle: String
    var prompt: String
    var baselineQuestions: [BaselineQuestion]
    /// Family extras first, then overlay additions; deduplicated.
    var taxonomyExtra: [String]
    var frameLine: String?
    var featured: Bool
    var source: Source
    /// Per-cluster wording for the `doors.sharper_question` template's
    /// `{sharper}` slot (Wave 1 retro amendment) — the pack, not a model,
    /// supplies it. Keys the taxonomy does not know are dropped at load
    /// (degrade, not trap — the validator is the authoring gate).
    var sharperQuestions: [ClusterID: String]
}

enum StudyPackError: Error, Equatable {
    /// The overlay names a family other than the one it was resolved against —
    /// `resolve.ts` throws here too.
    case familyMismatch(overlay: String, declares: String, resolvedAgainst: String)
    /// A baseline swap references a question id the family does not carry.
    case unknownSwap(overlay: String, replaces: String)
    /// A noun slot survived filling. Slot-or-die: the string never ships.
    case unfilledSlot(slot: String, text: String)
    /// No overlay, no family default — nothing on disk answers this pack id.
    case notFound(packId: String)
    /// The family file's `id` is not one of the seven (D5).
    case unknownFamily(String)
}

// MARK: - Resolution (the merge law)

enum StudyPackResolver {

    /// Fill the noun slots in one string. Any `{slot}` left afterwards is a
    /// thrown error — an unfilled slot must kill the sentence, never ship
    /// (0078; `resolve.ts` `fillSlots`). Single pass, so a noun value can
    /// never be re-scanned.
    static func fillSlots(_ text: String, noun: StudyPack.Noun) throws -> String {
        var out = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else {
                throw StudyPackError.unfilledSlot(slot: "{", text: text)
            }
            let name = String(rest[rest.index(after: open)..<close])
            switch name {
            case "app": out += noun.app
            case "open": out += noun.open
            case "session": out += noun.session
            case "feed": out += noun.feed
            default: throw StudyPackError.unfilledSlot(slot: name, text: text)
            }
            rest = rest[rest.index(after: close)...]
        }
        out += rest
        return out
    }

    /// The merge: overlay wins field-by-field, swaps replace in place, extras
    /// union — `resolve.ts` `resolvePack`, law for law.
    static func resolve(family: FamilyPackFile,
                        overlay: OverlayPackFile) throws -> StudyPack {
        guard overlay.family == family.id else {
            throw StudyPackError.familyMismatch(overlay: overlay.id,
                                                declares: overlay.family,
                                                resolvedAgainst: family.id)
        }
        guard let familyId = StudyFamily(rawValue: family.id) else {
            throw StudyPackError.unknownFamily(family.id)
        }

        let noun = StudyPack.Noun(app: overlay.noun.app,
                                  open: overlay.noun.open ?? "open",
                                  session: overlay.noun.session ?? "session",
                                  feed: overlay.noun.feed ?? "feed")

        // Baseline swaps replace the family question with the matching id,
        // keeping its position — the id names the semantic slot, so answers
        // keep pairing with it.
        var questions = family.baselineQuestions
        for swap in overlay.baselineSwaps ?? [] {
            guard let at = questions.firstIndex(where: { $0.id == swap.replaces }) else {
                throw StudyPackError.unknownSwap(overlay: overlay.id,
                                                 replaces: swap.replaces)
            }
            questions[at] = swap.question
        }

        var extras = family.taxonomyExtra
        for id in overlay.taxonomyExtra ?? [] where !extras.contains(id) {
            extras.append(id)
        }

        let frameLine = overlay.report?.frameLine ?? family.report?.frameLine

        return StudyPack(
            packId: overlay.id,
            family: familyId,
            label: family.label,
            noun: noun,
            pickerSubtitle: try fillSlots(overlay.pickerSubtitle, noun: noun),
            prompt: try fillSlots(overlay.prompt ?? family.prompt, noun: noun),
            baselineQuestions: try questions.map {
                StudyPack.BaselineQuestion(id: $0.id,
                                           text: try fillSlots($0.text, noun: noun))
            },
            taxonomyExtra: extras,
            frameLine: try frameLine.map { try fillSlots($0, noun: noun) },
            featured: overlay.featured ?? false,
            source: .overlay,
            // Overlay-over-family as a WHOLE-map override — the frame_line
            // precedent, and what the brief's "overlay-over-family" means in
            // resolve.ts's vocabulary for every other overridable field.
            sharperQuestions: sharperMap(overlay.sharperQuestions
                ?? family.sharperQuestions))
    }

    /// The no-overlay path (0078: unknown app → family defaults + noun swaps).
    static func familyDefault(family: FamilyPackFile,
                              appName: String) throws -> StudyPack {
        guard let familyId = StudyFamily(rawValue: family.id) else {
            throw StudyPackError.unknownFamily(family.id)
        }
        let noun = StudyPack.Noun(app: appName, open: "open",
                                  session: "session", feed: "feed")
        return StudyPack(
            packId: "\(family.id)_default",
            family: familyId,
            label: family.label,
            noun: noun,
            pickerSubtitle: try fillSlots(family.pickerSubtitlePattern, noun: noun),
            prompt: try fillSlots(family.prompt, noun: noun),
            baselineQuestions: try family.baselineQuestions.map {
                StudyPack.BaselineQuestion(id: $0.id,
                                           text: try fillSlots($0.text, noun: noun))
            },
            taxonomyExtra: family.taxonomyExtra,
            frameLine: try family.report?.frameLine.map { try fillSlots($0, noun: noun) },
            featured: false,
            source: .familyDefault,
            sharperQuestions: sharperMap(family.sharperQuestions))
    }

    /// String keys → `ClusterID`, dropping what the taxonomy does not know.
    private static func sharperMap(_ raw: [String: String]?) -> [ClusterID: String] {
        var out: [ClusterID: String] = [:]
        for (key, text) in raw ?? [:] {
            guard let id = ClusterID(rawValue: key), id != .unclassified else { continue }
            out[id] = text
        }
        return out
    }
}

// MARK: - The library (where packs live on this device)

/// Loads pack files from one directory tree — `Families/`, `Apps/`,
/// `Templates/templates.json` under `baseURL`. Production reads the app
/// bundle, where `project.yml` ships the `Packs/` directories as folder
/// references (globbed, so WP1b's additions ride in without a project edit);
/// tests read the repo via `#filePath` (the `StudyTestData` pattern). One
/// layout, two roots.
struct StudyPackLibrary {
    let baseURL: URL

    /// The shipped packs. Nil only when the bundle carries no resources at
    /// all, which no built app does.
    static var bundled: StudyPackLibrary? {
        Bundle.main.resourceURL.map { StudyPackLibrary(baseURL: $0) }
    }

    private static let decoder = JSONDecoder()

    func familyFile(_ id: String) throws -> FamilyPackFile {
        let url = baseURL.appendingPathComponent("Families/\(id).json")
        return try Self.decoder.decode(FamilyPackFile.self,
                                       from: Data(contentsOf: url))
    }

    /// The overlay for `packId`, or nil when no overlay file exists — absence
    /// is the family-default path, not an error.
    func overlayFile(_ packId: String) -> OverlayPackFile? {
        let url = baseURL.appendingPathComponent("Apps/\(packId).json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(OverlayPackFile.self, from: data)
    }

    /// Resolve a stored `Study.packId` to the pack it runs under.
    ///
    /// Three shapes, in order: an overlay id (`instagram`), an explicit
    /// family-default id (`social_feed_default`, what the picker mints for an
    /// unknown app), or a bare family id. `appName` fills the `{app}` noun on
    /// the family-default paths; an overlay carries its own.
    func resolvePack(id packId: String, appName: String) throws -> StudyPack {
        if let overlay = overlayFile(packId) {
            return try StudyPackResolver.resolve(family: try familyFile(overlay.family),
                                                 overlay: overlay)
        }
        if packId.hasSuffix("_default") {
            let familyId = String(packId.dropLast("_default".count))
            if StudyFamily(rawValue: familyId) != nil {
                return try StudyPackResolver.familyDefault(
                    family: try familyFile(familyId), appName: appName)
            }
        }
        if StudyFamily(rawValue: packId) != nil {
            return try StudyPackResolver.familyDefault(
                family: try familyFile(packId), appName: appName)
        }
        throw StudyPackError.notFound(packId: packId)
    }

    /// The frozen sentence templates, from this library's tree.
    func templates() throws -> StudyTemplates {
        try StudyTemplates(data: Data(contentsOf:
            baseURL.appendingPathComponent("Templates/templates.json")))
    }

    /// A fixture week from `Fixtures/` — the demo study's narrative (gate D4)
    /// and nothing else in production.
    func fixtureWeek(_ name: String) throws -> WeekInstance {
        let url = baseURL.appendingPathComponent("Fixtures/\(name)")
        return try WeekInstance.decoder().decode(WeekInstance.self,
                                                 from: Data(contentsOf: url))
    }
}
