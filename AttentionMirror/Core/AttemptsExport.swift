import Foundation
import SwiftData

/// Exports the user's reflections as JSON for the share sheet — local-first: your
/// data is yours (0009, reworked 0037). Reflection-centric now: one row per
/// `JournalEntry` (the words you typed or spoke), enriched from its `Attempt` (which
/// app, the on-device tag, how it was triggered). The onboarding demo is never
/// exported; sensitive entries keep their metadata but not their text.
enum AttemptsExport {
    struct Reflection: Codable {
        let timestamp: Date        // when the reflection was triggered
        let app: String
        let text: String?          // the words; null for sensitive entries
        let inputMethod: String    // "typed" | "spoken" | "mixed" | "unknown"
        let tag: String?           // on-device canonical key (kept for later analysis)
        let wordCount: Int
        let trigger: String        // human-readable provenance (see triggerName)
        let isSensitive: Bool
        let id: String             // stable across exports (the entry id)
    }

    struct Payload: Codable {
        let schemaVersion: Int
        let exportedAt: Date
        let reflections: [Reflection]
    }

    @MainActor
    static func write(ctx: ModelContext) -> URL? {
        let entries = (try? ctx.fetch(FetchDescriptor<JournalEntry>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        let attempts = (try? ctx.fetch(FetchDescriptor<Attempt>())) ?? []
        var attemptById: [UUID: Attempt] = [:]
        for a in attempts { attemptById[a.id] = a }

        let rows: [Reflection] = entries.compactMap { e in
            let attempt = e.attemptId.flatMap { attemptById[$0] }
            let surface = attempt?.surface ?? ""
            if surface == "onboardingDemo" { return nil }   // never export the demo

            let words = (e.transcript ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Reflection(
                timestamp: attempt?.startedAt ?? e.createdAt,
                app: attempt?.target?.displayName ?? "—",
                text: e.isSensitive || words.isEmpty ? nil : words,
                inputMethod: e.inputMethod,
                tag: attempt?.canonicalKey,
                wordCount: words.isEmpty ? 0 : words.split(whereSeparator: \.isWhitespace).count,
                trigger: triggerName(surface),
                isSensitive: e.isSensitive,
                id: e.id.uuidString)
        }

        let payload = Payload(schemaVersion: 2, exportedAt: Date(), reflections: rows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("attention-mirror-export.json")
        try? data.write(to: url)
        return url
    }

    /// Human-readable stand-in for `Attempt.surface`, so the export reads plainly.
    private static func triggerName(_ surface: String) -> String {
        switch surface {
        case "appIntent", "appIntentAllApps": return "reached for app"
        case Surface.manual:                  return "self-started"
        case "deepLink":                      return "deep link"
        case "safariExt":                     return "website"
        case "macAppOpen":                    return "app open"
        case "preview":                       return "preview"
        case "":                              return "unknown"
        default:                              return surface
        }
    }
}
