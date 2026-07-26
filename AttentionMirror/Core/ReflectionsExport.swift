import Foundation
import SwiftData

/// Exports the user's reflections as JSON for the share sheet — local-first: your
/// data is yours (0009, reworked 0045). Reflection-centric: one row per `Reach` that
/// carries words, read straight off the reach (which app, how it was triggered, how
/// many times it opened). The onboarding demo is never exported; sensitive entries
/// keep their metadata but not their text.
enum ReflectionsExport {
    struct Reflection: Codable {
        let timestamp: Date        // when the reach happened
        let app: String
        let text: String?          // the words; null for sensitive entries
        let inputMethod: String?   // "typed" | "spoken" | "mixed" | null
        let wordCount: Int
        let opens: Int             // how many times the app actually foregrounded
        let trigger: String        // human-readable provenance (see triggerName)
        let isSensitive: Bool
        let id: String             // stable across exports (the reach id)
    }

    struct Payload: Codable {
        let schemaVersion: Int
        let exportedAt: Date
        let reflections: [Reflection]
    }

    @MainActor
    static func write(ctx: ModelContext) -> URL? {
        let reaches = (try? ctx.fetch(FetchDescriptor<Reach>(
            predicate: #Predicate { $0.reflection != nil },
            sortBy: [SortDescriptor(\.at, order: .reverse)]))) ?? []

        let rows: [Reflection] = reaches.compactMap { r in
            if r.surface == "onboardingDemo" { return nil }   // never export the demo

            let words = (r.reflection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Reflection(
                timestamp: r.at,
                app: r.target?.displayName ?? r.webTarget?.displayName ?? "—",
                text: r.isSensitive || words.isEmpty ? nil : words,
                inputMethod: r.inputMethod,
                wordCount: words.isEmpty ? 0 : words.split(whereSeparator: \.isWhitespace).count,
                opens: r.opens.count,
                trigger: triggerName(r.surface),
                isSensitive: r.isSensitive,
                id: r.id.uuidString)
        }

        let payload = Payload(schemaVersion: 3, exportedAt: Date(), reflections: rows)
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
