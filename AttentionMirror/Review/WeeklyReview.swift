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

    // 0045 — the wrapped-deck slots, additive so stored reviews and lab
    // comparisons stay stable across prompt versions. Absent outside deck mode.
    /// Copy for the cards the manifest asked for, one slot per card. Joined
    /// to the manifest (and template-filled where missing) by CardDeck.build.
    var cards: [CardCopy]?
    /// The model's pick from the closed Archetype list, as a raw string on
    /// the wire; anything outside the enum falls back to the deterministic pick.
    var archetype: String?

    /// The five prose fields, joined for linting and word counts. Card copy is
    /// linted per slot (ReviewLint.checkDeck), not through this blob — the
    /// 230-word prose cap would misfire on a full deck.
    var allText: String {
        ([headline] + changed + steady + [noticing])
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static let empty = WeeklyReview(headline: "", changed: [], steady: [],
                                    noticing: "")
}
