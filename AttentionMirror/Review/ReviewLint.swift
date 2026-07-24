import Foundation

/// Post-generation checks (0040), deterministic and cheap. In the lab a failed
/// card is marked so ratings reflect what production would show; in production
/// a failed review demotes to `TemplateWriter` rather than showing copy that
/// breaks the product's rules.
enum ReviewLint {
    struct Verdict: Equatable {
        var emDash = false
        var bannedPhrase: String?
        var overLong = false
        /// Numerals in the output that appear nowhere in the digest — the
        /// mechanical half of Grounded (hallucinated or computed numbers).
        var strayNumbers: [String] = []
        // 0045 — the deck checks. Empty/nil when no deck was linted.
        /// Card slots whose copy blew its word cap ("essay", "topApp title").
        var overLongSlots: [String] = []
        /// A shame-vocabulary hit anywhere in the deck: the data does the
        /// roasting, the copy stays deadpan.
        var shameWord: String?
        var passed: Bool {
            !emDash && bannedPhrase == nil && !overLong && strayNumbers.isEmpty
                && overLongSlots.isEmpty && shameWord == nil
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
    /// by an app". A card that mildly roasts is shareable; one that shames is
    /// not, and the words below never help. Lowercased substring match, so
    /// "addict" also catches "addicted" and "addiction".
    static let shameVocabulary = [
        "addict", "wasted", "doomscroll", "guilty", "shame", "pathetic",
        "lazy", "failure",
    ]

    // 0045 — per-slot caps. Prompt asks for 6/30/120; the lint allows the
    // same kind of headroom maxWords does above the prose ceiling.
    static let titleMaxWords = 8      // prompt: six words or fewer
    static let captionMaxWords = 40   // prompt: thirty words or fewer
    static let essayMaxWords = 140    // prompt: 90 to 120, one screen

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

    /// The deck lint (0045): the base check over the five prose fields, plus
    /// per-slot word caps, per-card numeral scoping from the manifest, and the
    /// shame-vocabulary ban across everything user-visible. In production a
    /// failure demotes the failing deck to the template copy, same as prose.
    static func checkDeck(_ review: WeeklyReview, against digest: WeeklyDigest,
                          manifest: [CardManifestEntry]) -> Verdict {
        var v = check(review, against: digest)
        var everything = review.allText

        // Every numeral the manifest itself vouches for (the composer computed
        // them in Swift — e.g. the walked-away count, which is a legitimate
        // derived fact the digest set alone doesn't carry). Quotable anywhere
        // in the deck, prose fields included.
        let quoteAllowed = digest.allNumerals.union(
            manifest.flatMap { $0.allowedNumerals(in: digest) })
        v.strayNumbers = review.allText.numerals.filter { !quoteAllowed.contains($0) }

        for entry in manifest {
            guard let slot = review.cards?.first(where: { $0.kind == entry.kind.rawValue })
            else { continue }   // a missing slot is the resolver's problem, not a lint fail
            let slotText = slot.title + " " + slot.caption
            everything += " " + slotText

            v.emDash = v.emDash || slotText.contains(emDash)
            let lowered = slotText.lowercased()
            v.bannedPhrase = v.bannedPhrase ?? bannedPhrases.first { lowered.contains($0) }

            if wordCount(slot.title) > titleMaxWords {
                v.overLongSlots.append("\(entry.kind.rawValue) title")
            }
            let captionCap = entry.kind == .essay ? essayMaxWords : captionMaxWords
            if wordCount(slot.caption) > captionCap {
                v.overLongSlots.append(entry.kind.rawValue)
            }

            // Stat cards stay scoped to their own facts; the quote-shaped
            // cards may echo anything the document contains.
            let allowed: Set<String>
            switch entry.kind {
            case .essay, .ownWords, .archetype: allowed = quoteAllowed
            case .topApp, .clock, .walkedAway: allowed = entry.allowedNumerals(in: digest)
            }
            v.strayNumbers += slotText.numerals.filter { !allowed.contains($0) }
        }

        let loweredAll = everything.lowercased()
        v.shameWord = shameVocabulary.first { loweredAll.contains($0) }
        return v
    }

    private static func wordCount(_ s: String) -> Int {
        s.split(whereSeparator: \.isWhitespace).count
    }
}
