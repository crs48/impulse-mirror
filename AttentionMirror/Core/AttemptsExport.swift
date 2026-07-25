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

    /// The whole export: the reaches, and the diagnostics the app kept about them.
    struct Bundle: Codable {
        let exportedAt: Date
        let appVersion: String
        let attempts: [Row]
        /// The 0051 ledger. Codes and bounded details only — included so a user
        /// auditing their data sees everything the app retains, not just the parts
        /// they typed.
        let diagnostics: [FailureRecord]
    }

    /// Everything the app holds about the user's reaches, plus (0051) the failure
    /// ledger — because "your data is yours" has to include the diagnostics we keep
    /// *about* you, not only the reflections you wrote. The ledger holds no content,
    /// but a user auditing what the app retains should be able to see all of it in
    /// one file rather than trusting a claim.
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
        let bundle = Bundle(
            exportedAt: Date(),
            appVersion: BugReport.version(),
            attempts: rows,
            diagnostics: FailureLog.shared.records)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(bundle) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("attention-mirror-export.json")
        try? data.write(to: url)
        return url
    }
}
