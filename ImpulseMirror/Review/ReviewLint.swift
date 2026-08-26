import Foundation

/// Post-generation checks (0040), deterministic and cheap. The deck lint
/// retired with the card review (0080 swap); what stays is the prose check —
/// still exercised by `LiveDeskCanaryTests` and `ReviewTests` — and the two
/// vocabularies, which outlive the weekly review entirely: `StudyLint` bans
/// their union in every study-report sentence, and `GuidedReflection`'s copy
/// rules cite them.
enum ReviewLint {
    struct Verdict: Equatable {
        var emDash = false
        var bannedPhrase: String?
        var overLong = false
        /// Numerals in the output that appear nowhere in the digest — the
        /// mechanical half of Grounded (hallucinated or computed numbers).
        var strayNumbers: [String] = []
        var passed: Bool {
            !emDash && bannedPhrase == nil && !overLong && strayNumbers.isEmpty
        }
    }

    /// Coach-voice tells (0040). The review describes, it never advises,
    /// praises, or scolds. Lowercased substring match.
    static let bannedPhrases = [
        "try to", "consider ", "you should", "great job", "well done",
        "keep it up", "progress", "goal", "improve",
    ]

    /// The owner copy rule (0035): no em dashes in user-facing strings. Models
    /// love them more than any human does, so a prompt line is not enough.
    static let emDash: Character = "\u{2014}"

    /// v5 asks for 150 to 200 words on a rich week; the lint allows headroom
    /// above the prompt's ceiling before flagging, since the cap is editorial
    /// rather than structural.
    static let maxWords = 230

    /// Shame vocabulary (0045): the line between "in on the joke" and "judged
    /// by an app". The words below never help. Lowercased substring match, so
    /// "addict" also catches "addicted" and "addiction". `StudyLint` folds
    /// this list into its banned set, which is why it outlives the deck.
    static let shameVocabulary = [
        "addict", "wasted", "doomscroll", "guilty", "shame", "pathetic",
        "lazy", "failure",
    ]

    static func check(_ review: WeeklyReview, against digest: WeeklyDigest) -> Verdict {
        var v = Verdict()
        let text = review.allText
        v.emDash = text.contains(emDash)
        let lowered = text.lowercased()
        v.bannedPhrase = bannedPhrases.first { lowered.contains($0) }
        v.overLong = text.split(whereSeparator: \.isWhitespace).count > maxWords
        let allowed = digest.allNumerals
        v.strayNumbers = text.numerals.filter { !allowed.contains($0) }
        return v
    }
}
