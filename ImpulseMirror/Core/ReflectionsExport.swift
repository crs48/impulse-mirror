import Foundation
import SwiftData

/// Exports the user's reach log as JSON for the share sheet — local-first: your
/// data is yours (0009, reworked 0045, slimmed 0054). A plain user feature since
/// 0086: the button lives in Settings' Privacy section, always visible (it spent
/// 0066–0086 as a developer row).
///
/// **Reach-centric since schema 7 (0093).** It was reflection-centric until
/// then — one row per reach that carried words — which quietly dropped the
/// majority of the log: every skipped intercept, every reach that slid through
/// while paused, every close question tapped and abandoned. Those rows are the
/// denominator. Without them the file cannot reproduce the count the mirror
/// itself shows, so it could not be analysed, only read. Now every stored reach
/// exports, and a row with no words says so in `inputMethod`.
///
/// Nothing in the file is redacted. Sensitivity went flat in 0054 (there is no
/// per-target flag to honour), and the export carries every reflection in full;
/// the flat app lock covers the button instead. The only rows withheld are the
/// two DEBUG fabrications, which are not the user's data at all.
///
/// ## Deferred: stream the write (0093)
///
/// `write` does everything at once and on the main actor. It materialises every
/// `Reach` the store holds, then a parallel array of rows, then the whole
/// pretty-printed `Data`, and only then writes a byte — so peak memory scales
/// with the length of the user's history, and the UI is frozen throughout.
/// Measured on the simulator, at 100 reaches a day: a month is 1.0MB / 0.08s,
/// three months 3.1MB / 0.23s, a year 36,500 rows for 12.6MB / 1.03s. Strictly
/// linear, ~362 bytes and ~28µs a row, so a phone at a year means seconds of
/// held main thread, and three years extrapolates to ~38MB. That extrapolation
/// is NOT measured: the 109,500-row probe died while seeding its own in-memory
/// store, which says nothing about this code.
///
/// Deliberately not fixed yet, because a year works and the measurement says
/// the shape is linear rather than cliff-edged. The fix, when a multi-year
/// store is worth the code: page the fetch with `fetchOffset` / `fetchLimit`
/// and append each encoded row to a `FileHandle`, which holds memory flat at
/// any history length, and run it against a background `ModelActor` context so
/// the main thread stays free. Pretty-printing stays either way (Ananta) — it
/// is ~35% of the bytes and the file is meant to be readable.
///
/// Whoever does it: `ExportReflectionsRow` latches on `isWriting` today, and
/// that latch is only double-tap protection, not a cure for the freeze.
enum ReflectionsExport {
    /// `inputMethod` for a reach that holds no words: a skipped intercept, a
    /// paused slide-through, an abandoned close question. Not an `InputMethod`
    /// case — nothing writes it to the store, where the absence of words is
    /// still `nil`. It exists so the export's column is total, and a crunch of
    /// the file can group on it instead of special-casing null.
    static let noWords = "none"
    /// Words whose provenance the store does not record (a pre-`inputMethod`
    /// row). Distinct from `noWords`: there IS a reflection here.
    static let unknownInput = "unknown"

    /// One exported reach. Named `Row` rather than `Reach` so it never shadows
    /// the model inside this file — the two are one-to-one but not the same shape.
    struct Row: Codable {
        /// When the event happened. For an "after closing" row this is when
        /// the SESSION ENDED (the close fire carried in the notification),
        /// not when the user got around to replying — so the journal order is
        /// the order of the sessions the words describe (0087).
        let timestamp: Date
        let app: String
        /// The app's stable identity for grouping across a rename: the frozen
        /// catalog key where there is one (0091), else the scheme or bundle id,
        /// else the host for a web reach. Null for a grandfathered custom
        /// target that has none of them — group those by `app` (0093).
        let appKey: String?
        let text: String?          // the words; null when the reach carries none
        // 0071 added "buttons" (the guided drawer composed the sentence and it
        // was saved untouched). No `schemaVersion` bump: the field's shape is
        // unchanged and it was always a nullable string.
        /// "typed" | "spoken" | "buttons" | "mixed" | "none" | "unknown".
        /// Never null since schema 7: a reach with no words reads `noWords`.
        let inputMethod: String
        let wordCount: Int
        let trigger: String        // human-readable provenance (see triggerName)
        /// The machine axis for analysis (0087): "open" | "close" | "journal",
        /// from `Surface.eventClass`. An unknown surface from an older store
        /// exports "open", matching how every reader degrades.
        let event: String
        /// Did a reflection surface appear (true), or did the app slide open
        /// silently while paused or under a counting-only style (false)? The
        /// only record of that distinction, and unexportable until schema 7.
        let intercepted: Bool
        /// Does this row count as a reach, by the app's own single counting
        /// boundary (`MirrorStats.uncounted`)? False for journaling and for a
        /// session note written after closing, whose open was already counted
        /// at the time. **Sum `counted` rather than rows** and the file agrees
        /// with the mirror; nothing here is a second row for one open (0093).
        let counted: Bool
        let id: String             // stable across exports (the reach id)

        /// Written out by hand for one reason: synthesised `Codable` encodes a
        /// nil optional with `encodeIfPresent`, which OMITS the key. An
        /// analysis file wants a stable column set — `text` and `appKey` are
        /// the two that can be absent, and a reader should find them as
        /// explicit nulls rather than have to know they might be missing
        /// (0093). Everything else here is the memberwise default.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(timestamp, forKey: .timestamp)
            try c.encode(app, forKey: .app)
            try c.encode(appKey, forKey: .appKey)
            try c.encode(text, forKey: .text)
            try c.encode(inputMethod, forKey: .inputMethod)
            try c.encode(wordCount, forKey: .wordCount)
            try c.encode(trigger, forKey: .trigger)
            try c.encode(event, forKey: .event)
            try c.encode(intercepted, forKey: .intercepted)
            try c.encode(counted, forKey: .counted)
            try c.encode(id, forKey: .id)
        }
    }

    struct Payload: Codable {
        let schemaVersion: Int
        let exportedAt: Date
        let reaches: [Row]
    }

    /// What was written, so the share drawer can say what is in the file before
    /// it leaves the device (0093). Counted from the rows that actually went in,
    /// never from a second fetch: a number that disagrees with the file would be
    /// worse than no number.
    ///
    /// **`reaches` and `notes` split on the app's own counting boundary**, and
    /// the split is not cosmetic (0093 review). The file holds both kinds, so a
    /// summary that called every row a reach would contradict the mirror for any
    /// user who has ever journaled or answered an after-closing question — the
    /// exact confusion the row-level `counted` column exists to prevent.
    struct Written {
        let url: URL
        /// Rows that count as reaches (`counted == true`). This is the number
        /// the mirror shows for the same span.
        let reaches: Int
        /// Rows that are not reaches: journaling, and after-closing session
        /// notes whose open was already counted at the time.
        let notes: Int
        let withWords: Int
        let earliest: Date?
        let latest: Date?
        let bytes: Int

        /// Every row in the file.
        var rows: Int { reaches + notes }
    }

    private static var exportURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("impulse-mirror-export.json")
    }

    /// Remove the exported file once the share sheet closes (0054 review): the
    /// full-text JSON should not outlive its Face ID gated moment in tmp.
    static func cleanup() {
        try? FileManager.default.removeItem(at: exportURL)
    }

    @MainActor
    static func write(ctx: ModelContext) -> Written? {
        // Unfiltered on purpose (0093): every stored reach, worded or not.
        // The journal and the digest filter — their job is to show the user
        // something — and this one's is to hand over what the store holds.
        // That includes web reflections the shipping UI can no longer reach,
        // for which this is the user's only remaining door (0086).
        let reaches = (try? ctx.fetch(FetchDescriptor<Reach>(
            sortBy: [SortDescriptor(\.at, order: .reverse)]))) ?? []

        let rows: [Row] = reaches.compactMap { r in
            // Never export the demo surfaces — neither DEBUG seed data nor
            // preview runs read as genuine entries (0054; aligned with the
            // corpus's demo exclusion in pass 2). 0072 removed a third,
            // `onboardingDemo`, with the flow that was its only writer.
            if r.surfaceKind == .demoSeed || r.surfaceKind == .preview { return nil }

            let words = (r.reflection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Row(
                timestamp: r.at,
                app: r.target?.displayName ?? r.webTarget?.displayName ?? "—",
                appKey: appKey(r),
                text: words.isEmpty ? nil : words,
                inputMethod: words.isEmpty ? noWords : (r.inputMethod ?? unknownInput),
                wordCount: words.isEmpty ? 0 : words.split(whereSeparator: \.isWhitespace).count,
                trigger: triggerName(r.surface),
                event: Surface(rawValue: r.surface)?.eventClass ?? "open",
                intercepted: r.intercepted,
                counted: !MirrorStats.uncounted.contains(r.surface),
                id: r.id.uuidString)
        }

        // schemaVersion 7 (0093): the file is the whole reach log now, so the
        // payload's rows are `reaches`, not `reflections`, and wordless rows
        // are in it. New columns: `intercepted`, `counted`, `appKey`. Changed:
        // `inputMethod` is no longer nullable.
        // (6, 0087: rows gained `event`. 5, 0054: `opens` is gone — not a
        // metric we track — and so is `isSensitive`; sensitivity went flat, so
        // rows carry full text and the share action sits behind the app lock.)
        let payload = Payload(schemaVersion: 7, exportedAt: Date(), reaches: rows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return nil }
        let url = exportURL
        do { try data.write(to: url) } catch { return nil }
        // Rows are sorted newest first, so the ends of the array ARE the range.
        let counted = rows.filter(\.counted).count
        return Written(url: url,
                       reaches: counted,
                       notes: rows.count - counted,
                       withWords: rows.filter { $0.text != nil }.count,
                       earliest: rows.last?.timestamp,
                       latest: rows.first?.timestamp,
                       bytes: data.count)
    }

    /// The stable grouping key for a reach's app, preferring the identity that
    /// survives a rename. Empty strings are not keys — a `Target` defaults
    /// `urlScheme` to `""` — so each candidate is checked for content.
    private static func appKey(_ r: Reach) -> String? {
        let candidates = [r.target?.catalogKey,
                          r.target?.urlScheme,
                          r.target?.bundleIdentifier,
                          r.webTarget?.host]
        return candidates.compactMap { $0 }.first { !$0.isEmpty }
    }

    /// Human-readable rendering of `Reach.surface`, so the export reads plainly.
    /// Exhaustive over the typed vocabulary (0054); an unknown string from an
    /// older store falls through as itself rather than trapping.
    private static func triggerName(_ surface: String) -> String {
        guard let kind = Surface(rawValue: surface) else {
            return surface.isEmpty ? "unknown" : surface
        }
        switch kind {
        case .appIntent:                    return "reached for app"
        case .manual:                       return "self-started"
        case .closeIntent:                  return "after closing"
        case .deepLink:                     return "deep link"
        case .safariExt:                    return "website"
        case .macAppOpen:                   return "app open"
        case .preview:                      return "preview"
        case .demoSeed:                     return "demo"   // filtered out above; belt and braces
        }
    }
}
