import Foundation

/// One weekly review, regardless of who wrote it (0039/0040). The same four
/// sections are the OpenRouter JSON schema, the template writer's output, and
/// (later, 0039 Track B) the PCC `@Generable` shape — so the UI has exactly one
/// rendering path and blind lab cards are indistinguishable by structure.
struct WeeklyReview: Codable, Equatable {
    var headline: String       // one sentence, the week in a glance
    var changed: [String]      // up to 3 observations that differ from the prior week
    var steady: [String]       // up to 3 that held
    var noticing: String       // one sentence, the clearest thread in the week

    // 0045 — the wrapped-deck slots. The deck itself is retired (0080 swap):
    // nothing joins these to a manifest or renders them any more. They stay
    // on the wire shape because the bench's drift ratchet pins the decoded
    // review golden with card slots populated (`decoded-review.json`, see
    // CardWireTypes.swift) — WP10 owns retiring the bench's deck mode.
    /// Copy slots for the document's Cards block, one per card kind.
    var cards: [CardCopy]?
    /// The model's pick from the closed Archetype list, as a raw string on
    /// the wire.
    var archetype: String?

    /// The four prose fields, joined for linting and word counts.
    var allText: String {
        ([headline] + changed + steady + [noticing])
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static let empty = WeeklyReview(headline: "", changed: [], steady: [],
                                    noticing: "")
}
