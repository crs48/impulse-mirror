import Foundation
import SwiftData

/// Exports all logged attempts as JSON to a temp file for the share sheet
/// (0009 Phase 6, and a nod to the local-first promise: your data is yours).
enum AttemptsExport {
    struct Row: Codable {
        let app: String
        let outcome: String
        let reason: String?
        let startedAt: Date
        let secondsToDecide: Double
        let surface: String
    }

    @MainActor
    static func write(ctx: ModelContext) -> URL? {
        let attempts = (try? ctx.fetch(FetchDescriptor<Attempt>())) ?? []
        let rows = attempts.map {
            Row(app: $0.target?.displayName ?? "—",
                outcome: $0.outcome,
                reason: $0.reasonLabel,
                startedAt: $0.startedAt,
                secondsToDecide: $0.secondsToDecide,
                surface: $0.surface)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(rows) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("attention-mirror-export.json")
        try? data.write(to: url)
        return url
    }
}
