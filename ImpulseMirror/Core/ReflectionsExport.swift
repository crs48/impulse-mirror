import Foundation
import SwiftData

/// Exports the user's reflections as JSON for the share sheet — local-first: your
/// data is yours (0009, reworked 0045, slimmed 0054). A plain user feature since
/// 0086: the button lives in Settings' Privacy section, always visible (it spent
/// 0066–0086 as a developer row). Reflection-centric: one row per `Reach` that
/// carries words, read straight off the reach (which app, how it was triggered).
/// Demo surfaces are never exported. Every reflection exports in full; when the
/// flat app lock is on, the export button authenticates first (0054).
enum ReflectionsExport {
    struct Reflection: Codable {
        /// When the event happened. For an "after closing" row this is when
        /// the SESSION ENDED (the close fire carried in the notification),
        /// not when the user got around to replying — so the journal order is
        /// the order of the sessions the words describe (0087).
        let timestamp: Date
        let app: String
        let text: String?          // the words; null when the reflection was empty
        // 0071 added "buttons" (the guided drawer composed the sentence and it
        // was saved untouched). No `schemaVersion` bump: the field's shape is
        // unchanged and it was always a nullable string.
        let inputMethod: String?   // "typed" | "spoken" | "buttons" | "mixed" | null
        let wordCount: Int
        let trigger: String        // human-readable provenance (see triggerName)
        /// The machine axis for analysis (0087): "open" | "close" | "journal",
        /// from `Surface.eventClass`. An unknown surface from an older store
        /// exports "open", matching how every reader degrades.
        let event: String
        let id: String             // stable across exports (the reach id)
    }

    struct Payload: Codable {
        let schemaVersion: Int
        let exportedAt: Date
        let reflections: [Reflection]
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
    static func write(ctx: ModelContext) -> URL? {
        // Same "has words" test as the journal (0066 review fix): an empty
        // string is not an entry there, a quote in the mirror, or a row here.
        // Three predicates over one concept had drifted to two answers.
        // Deliberately NOT filtered to app reaches, unlike the journal and the
        // digest (0086, upholding 0066's reasoning): the export's job is to
        // hand over everything the store actually holds — including web
        // reflections the shipping UI can no longer reach, for which this is
        // the user's only remaining door.
        let reaches = (try? ctx.fetch(FetchDescriptor<Reach>(
            predicate: #Predicate { $0.reflection != nil && $0.reflection != "" },
            sortBy: [SortDescriptor(\.at, order: .reverse)]))) ?? []

        let rows: [Reflection] = reaches.compactMap { r in
            // Never export the demo surfaces — neither DEBUG seed data nor
            // preview runs read as genuine entries (0054; aligned with the
            // corpus's demo exclusion in pass 2). 0072 removed a third,
            // `onboardingDemo`, with the flow that was its only writer.
            if r.surfaceKind == .demoSeed || r.surfaceKind == .preview { return nil }

            let words = (r.reflection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Reflection(
                timestamp: r.at,
                app: r.target?.displayName ?? r.webTarget?.displayName ?? "—",
                text: words.isEmpty ? nil : words,
                inputMethod: r.inputMethod,
                wordCount: words.isEmpty ? 0 : words.split(whereSeparator: \.isWhitespace).count,
                trigger: triggerName(r.surface),
                event: Surface(rawValue: r.surface)?.eventClass ?? "open",
                id: r.id.uuidString)
        }

        // schemaVersion 6 (0087): rows gained `event` — a new field is a shape
        // change, unlike 0071's new inputMethod *value*, which bumped nothing.
        // (5, from 0054: `opens` is gone — not a metric we track — and so is
        // `isSensitive`; sensitivity went flat, so rows carry full text and the
        // share action itself sits behind the app lock.)
        let payload = Payload(schemaVersion: 6, exportedAt: Date(), reflections: rows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return nil }
        let url = exportURL
        try? data.write(to: url)
        return url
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
