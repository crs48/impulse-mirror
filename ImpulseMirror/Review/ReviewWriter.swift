import Foundation

/// Equatable since 0056: `GenerationOutcome` now carries the error that caused a
/// retry or an abandonment, and a test asserting *which* failure happened is the
/// difference between "the week failed" and "the week failed for the reason we
/// think it did".
enum ReviewError: Error, Equatable {
    case belowEvidenceFloor
    case upstream(status: Int, message: String?)
    case malformedResponse
    /// The model ran out of max_tokens mid-JSON (finish_reason "length") —
    /// a budget problem, not a schema one, and the lab card should say so.
    case truncated
    case missingKey
}

extension ReviewError: CustomStringConvertible {
    /// Human-readable, because these strings surface on lab cards and in the
    /// ratings export where "upstream(status:)" noise helps nobody.
    ///
    /// **Never send this off-device (0052).** `.upstream`'s `message` carries the
    /// provider's own error text, including up to 300 characters of
    /// `metadata.raw` — and a provider rejecting a request commonly echoes the
    /// offending content back, which for us means the digest: app names and
    /// reflections. Use `telemetryCode` for anything that leaves the device.
    var description: String {
        switch self {
        case .belowEvidenceFloor: "below the evidence floor"
        case .missingKey: "no API key"
        case .malformedResponse: "response was not valid review JSON"
        case .truncated: "output hit max_tokens and was cut off mid-JSON"
        case .upstream(let status, let message): "HTTP \(status): \(message ?? "no message")"
        }
    }

    /// The transmit-safe projection (0052): the case, plus an HTTP status for
    /// `.upstream`. Closed by construction — there is no path by which provider
    /// text, a digest, or a reflection can reach it.
    ///
    /// This is the distinction `sendDefaultPii = false` does not make for you: an
    /// SDK cannot know that one of your own error strings is a user's words.
    var telemetryCode: String {
        switch self {
        case .belowEvidenceFloor: "below_floor"
        case .missingKey: "missing_key"
        case .malformedResponse: "malformed_response"
        case .truncated: "truncated"
        case .upstream(let status, _): "upstream_\(status)"
        }
    }
}

/// A thing that can turn a digest into a review (0039). Implementations today:
/// `TemplateWriter` (the floor) and `OpenRouterWriter` (.byok, the lab). The
/// PCC writer (0039 Track B) and the worker mode (Track C) slot in behind the
/// same shape, so which backend ships can be decided after the lab has shown
/// whether the feature is any good.
protocol ReviewWriter {
    /// What lands in `StoredReview.writer`: "template", or the model id.
    /// Recorded per generation because a review can fall back to the floor
    /// mid-flight (0050), and a stored week must say who actually wrote it.
    var name: String { get }
    /// Cheap, side-effect-free, re-checked every generation.
    var isAvailable: Bool { get }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview
}

/// Try each writer in turn, stopping at the first that produces a review (0056).
///
/// This is the **only** fallback left in the generation path, and the distinction
/// matters: a different model still writes a real review, whereas the template
/// floor this replaced wrote something that merely looked like one. Falling
/// sideways is honest; falling downwards was not.
///
/// A class, not a struct, for one reason: `name` must report the model that
/// *actually* wrote the week, not the one we hoped would. A stored review whose
/// `writer` names the primary while a fallback did the work would hide exactly
/// the problem the fallback exists to survive — a primary that has been quietly
/// broken for a month.
///
/// Errors that are about the request rather than the model — a below-floor
/// digest, a missing key — stop the walk immediately. There is no point asking
/// four models the same malformed question.
final class ModelChainWriter: ReviewWriter {
    private let writers: [ReviewWriter]
    private(set) var name: String

    init(writers: [ReviewWriter]) {
        precondition(!writers.isEmpty, "a chain with no writers can never produce a review")
        self.writers = writers
        self.name = writers[0].name
    }

    var isAvailable: Bool { writers.contains { $0.isAvailable } }

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        var lastError: Error = ReviewError.missingKey
        for writer in writers {
            do {
                let review = try await writer.write(digest)
                name = writer.name
                return review
            } catch ReviewError.belowEvidenceFloor {
                throw ReviewError.belowEvidenceFloor      // the digest, not the model
            } catch ReviewError.missingKey {
                throw ReviewError.missingKey              // the credential, not the model
            } catch {
                if writer.name != writers.last?.name {
                    Log.review.notice(
                        "model \(writer.name, privacy: .public) failed, trying the next")
                }
                lastError = error
            }
        }
        throw lastError
    }
}

/// The deterministic yardstick (0038/0040). Always available, needs no network,
/// and quotes the digest verbatim.
///
/// **Not a shipping writer since 0056**, and since the 0080 swap there is no
/// weekly generation path left for it to fall back into at all. It survives
/// for exactly one job: `LiveDeskCanaryTests`' "the model's copy must not be
/// this" baseline, which is what catches a desk that starts answering with
/// canned text. (The on-device Review Lab, its other reader, retired with the
/// deck; the TS bench in `lab/` is the surviving prompt tool.)
struct TemplateWriter: ReviewWriter {
    var name: String { "template" }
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
        // 0055 — these used to read `digest.findings`, a section the app has
        // never produced, so `steady` was always empty and `noticing` was always
        // one hardcoded sentence. Both now come from the same verified digest
        // facts the essay card quotes: the busiest hour, and the shape of the
        // week. Still lint-clean by construction — every numeral is the
        // digest's own.
        let steady = digest.apps.dropFirst().prefix(2).map { app in
            "\(app.app): \(app.comparison ?? "\(app.reaches) reaches")."
        }
        let noticing: String
        if let peak = Self.busiestHour(digest) {
            noticing = "Your reaches cluster around \(peak.twelveHourLabel)."
        } else if let top = digest.apps.first {
            noticing = "\(top.app) took more of your week than anything else."
        } else {
            noticing = "A quiet week, with not much pattern to speak of."
        }
        return WeeklyReview(headline: headline,
                            changed: Array(changed),
                            steady: Array(steady),
                            noticing: noticing)
    }
}

extension TemplateWriter {
    /// The clock derivation, shared with the manifest so the noticing line
    /// and the document's clock card can never name different hours.
    fileprivate static func busiestHour(_ digest: WeeklyDigest) -> Int? {
        CardComposer.dominantHour(digest.hourHistogram)
    }
}
