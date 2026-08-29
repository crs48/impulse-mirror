// The Review Lab's rating store — DEBUG only, like the lab itself
// (`ModelLabView`), which is its only caller. Nothing here has a shipping
// path, so nothing here belongs in a shipping binary.
#if DEBUG
import Foundation

/// One blind rating (0040): the five rubric axes plus everything needed to
/// attribute it later (model, prompt version, temperature, tokens, cost). This
/// dataset drives the model shortlist, prompt regressions, and the 0039
/// Track C go/no-go, so it persists and exports.
struct LabRating: Codable, Identifiable {
    var id = UUID()
    var fixture: String
    var model: String              // model id, or "template"
    var promptVersion: String
    var temperature: Double
    // 1...5 each. Grounded, Tone, Specific, Fresh, Human (0040 rubric).
    var grounded: Int
    var tone: Int
    var specific: Int
    var fresh: Int
    var human: Int
    var lintPassed: Bool
    var inputTokens: Int
    var outputTokens: Int
    var costUSD: Double
    var latencyMs: Int
    var ratedAt: Date
    /// Set when the generation failed; scores are zero and meaningless then.
    /// Optional so rows written before this field existed still decode.
    var error: String?
    /// 0041 — which qualitative layers rode along: "log+reflections", "log",
    /// or "numbers". Attributes the layer A/B; optional for old rows.
    var layers: String?
    // 0046 — saga run attribution, all optional so old rows still decode.
    /// The saga week this card came from ("saga-week-2"); nil outside sagas.
    var weekName: String?
    /// "chained" or "off" for saga rows; nil outside sagas.
    /// The one per-arc progression score, recorded on the arc's last card.
    var arcScore: Int?

    var average: Double { Double(grounded + tone + specific + fresh + human) / 5 }
}

/// Append-only JSON file in Application Support. Loaded whole (hundreds of
/// rows at most) and exported via the share sheet as-is.
@MainActor
final class LabRatingStore {
    static let shared = LabRatingStore()

    let fileURL: URL
    private(set) var ratings: [LabRating]

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("review-lab-ratings.json")
        if let data = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode([LabRating].self, from: data) {
            ratings = loaded
        } else {
            ratings = []
        }
    }

    func append(_ rows: [LabRating]) {
        ratings.append(contentsOf: rows)
        try? Self.encoder.encode(ratings).write(to: fileURL, options: .atomic)
    }

    /// The whole dataset as pretty JSON, for the copy-to-clipboard path.
    func jsonString() -> String {
        (try? Self.encoder.encode(ratings)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}
#endif
