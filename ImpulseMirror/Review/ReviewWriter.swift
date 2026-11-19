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
    case serviceNotConfigured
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
        case .serviceNotConfigured: "review service is not configured"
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
        case .serviceNotConfigured: "service_not_configured"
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
/// quotes the digest verbatim, and is the bar every model must beat: it rides
/// along as an unmarked card in every lab session, and if it ever wins blind,
/// that is the 0038 "don't ship AI" decision gate firing.
///
/// **Not a shipping writer since 0056.** It is deliberately unreachable from
/// `WeeklyReviewCoordinator`: as the past-deadline fallback it made a broken
/// pipeline indistinguishable from a healthy one — the user got a polished
/// review either way, and `StoredReview.writer` was the only witness. It stays
/// here as the lab's baseline and as the canary's "the model's copy must not be
/// this" assertion, which is the only thing keeping it honest. Nothing in the
/// generation path may construct one.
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
    /// The deck floor (0045): deterministic copy for every manifested card,
    /// quoting the digest verbatim so it is deck-lint-clean by construction.
    /// This is what renders when the model fails, the lint demotes, or a slot
    /// comes back empty — the carousel never shows a hole.
    static func deckCopy(for digest: WeeklyDigest,
                         manifest: [CardManifestEntry]) -> (copy: [CardCopy], archetype: Archetype) {
        let copy = manifest.map { entry -> CardCopy in
            switch entry.kind {
            case .essay:
                return CardCopy(kind: entry.kind.rawValue,
                                title: "Your week",
                                caption: essay(for: digest))
            case .topApp:
                let top = digest.apps[0]
                // The face already shows the app and the big reach count;
                // the caption carries the comparison when there is one.
                let caption = top.comparison.map { "\($0.capitalizedFirst)." }
                    ?? "Your most-reached app this week."
                return CardCopy(kind: entry.kind.rawValue,
                                title: "Main character", caption: caption)
            case .clock:
                let hour = entry.peakHour ?? 0
                return CardCopy(kind: entry.kind.rawValue,
                                title: "The witching hour",
                                caption: "Your reaches peak around \(hour.twelveHourLabel). Every week has a clock. This was yours.")
            case .ownWords:
                return CardCopy(kind: entry.kind.rawValue,
                                title: "In your own words",
                                caption: quotableLine(from: digest)
                                    ?? "A week of answers, spoken out loud. They are all still yours.")
            case .archetype:
                return CardCopy(kind: entry.kind.rawValue,
                                title: CardComposer.archetype(for: digest).rawValue,
                                caption: "The week, in one label. Wear it lightly.")
            }
        }
        return (copy, CardComposer.archetype(for: digest))
    }

    /// The clock card's own derivation, reused verbatim so the review's
    /// noticing line and the card can never name different hours.
    fileprivate static func busiestHour(_ digest: WeeklyDigest) -> Int? {
        CardComposer.dominantHour(digest.hourHistogram)
    }

    /// The digest's facts in the essay line protocol (0048): the totals as
    /// the lede, one plain fact per "- " bullet line. Numbers verbatim,
    /// comparisons pre-formatted, no adjectives the digest didn't earn —
    /// and the offline deck preview exercises the structured rendering.
    private static func essay(for digest: WeeklyDigest) -> String {
        let appCount = digest.apps.count
        var lines = ["You reached for \(appCount == 1 ? "an app" : "your apps") \(digest.totalReaches) times this week."]
        lines += digest.apps.prefix(3).map { app in
            "- \(app.app): \(app.comparison ?? "\(app.reaches) reaches")."
        }
        if digest.firstWeek {
            lines.append("- Your first week in the mirror. Next week has something to compare to.")
        }
        return lines.joined(separator: "\n")
    }

    /// The first user line from the reflections that can carry a card on its
    /// own: short enough, and clean against the copy rules (the fixtures
    /// include hostile labels on purpose — quoting is not exempt from lint).
    private static func quotableLine(from digest: WeeklyDigest) -> String? {
        for answer in digest.quotable {
            let words = answer.split(whereSeparator: \.isWhitespace)
            guard (3...28).contains(words.count),
                  !answer.contains(ReviewLint.emDash),
                  ReviewLint.bannedPhrases.allSatisfy({ !answer.lowercased().contains($0) }),
                  ReviewLint.shameVocabulary.allSatisfy({ !answer.lowercased().contains($0) })
            else { continue }
            return "\u{201C}\(answer)\u{201D}"
        }
        return nil
    }

}

private extension String {
    var capitalizedFirst: String {
        guard let first = first else { return self }
        return first.uppercased() + dropFirst()
    }
}
