import Foundation

enum ReviewError: Error {
    case belowEvidenceFloor
    case upstream(status: Int, message: String?)
    case malformedResponse
    case missingKey
}

extension ReviewError: CustomStringConvertible {
    /// Human-readable, because these strings surface on lab cards and in the
    /// ratings export where "upstream(status:)" noise helps nobody.
    var description: String {
        switch self {
        case .belowEvidenceFloor: "below the evidence floor"
        case .missingKey: "no API key"
        case .malformedResponse: "response was not valid review JSON"
        case .upstream(let status, let message): "HTTP \(status): \(message ?? "no message")"
        }
    }
}

/// A thing that can turn a digest into a review (0039). Implementations today:
/// `TemplateWriter` (the floor) and `OpenRouterWriter` (.byok, the lab). The
/// PCC writer (0039 Track B) and the worker mode (Track C) slot in behind the
/// same shape, so which backend ships can be decided after the lab has shown
/// whether the feature is any good.
protocol ReviewWriter {
    /// Cheap, side-effect-free, re-checked every generation.
    var isAvailable: Bool { get }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview
}

/// The deterministic floor (0038/0040). Always available, needs no network,
/// quotes the digest verbatim, and is the bar every model must beat: it rides
/// along as an unmarked card in every lab session, and if it ever wins blind,
/// that is the 0038 "don't ship AI" decision gate firing.
struct TemplateWriter: ReviewWriter {
    var isAvailable: Bool { true }

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        guard digest.meetsEvidenceFloor else { throw ReviewError.belowEvidenceFloor }
        // Every sentence below is either a digest string verbatim or a count the
        // digest's allowed-numerals set includes, so the template is lint-clean
        // by construction.
        let headline = "\(digest.totalReaches) reaches across \(digest.apps.count) "
            + (digest.apps.count == 1 ? "app" : "apps") + " this week."
        let changed = digest.firstWeek
            ? []
            : digest.apps.compactMap { app in
                app.comparison.map { "\(app.app): \($0)." }
              }.prefix(3)
        let steady = digest.findings.dropFirst().prefix(2).map(\.sentence)
        let noticing = digest.findings.first?.sentence
            ?? "A quiet week, with not much pattern to speak of."
        return WeeklyReview(headline: headline,
                            changed: Array(changed),
                            steady: Array(steady),
                            noticing: noticing,
                            paragraph: nil)
    }
}
