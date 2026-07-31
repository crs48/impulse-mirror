import Foundation

/// The wrapped-review card contract (0045). Swift decides which cards a week
/// has earned (`CardComposer`, evidence-gated like 0037's insights); the model
/// only fills copy slots — a title and a caption per card — and picks one
/// archetype from the closed list below. It never chooses cards and never
/// computes a number.
enum CardKind: String, Codable, CaseIterable {
    case essay          // hero: the week in 90-120 words, one screen
    case topApp         // apps[0] stat card ("Main Character")
    case clock          // peak-hour card ("The Witching Hour")
    case ownWords       // one verbatim quote from the week's reflections
    case archetype      // closed-enum identity label (the closer)
}

/// One card the composer selected, with every numeral its copy may use.
/// `numbers` is the lint scope for the stat cards; the quote-shaped cards
/// (essay, ownWords, archetype) lint against the digest's full allowed set,
/// because they may legitimately echo anything the document contains.
struct CardManifestEntry: Codable, Equatable {
    var kind: CardKind
    var app: String?        // topApp
    var peakHour: Int?      // clock
    var numbers: [Int]

    /// The numerals this card's copy may contain. Mirrors the digest's
    /// generosity rule (WeeklyDigest.allNumerals): 12-hour conversions of a
    /// peak hour are legitimate quotes of the same fact.
    func allowedNumerals(in digest: WeeklyDigest) -> Set<String> {
        switch kind {
        case .essay, .ownWords, .archetype:
            return digest.allNumerals
        case .topApp, .clock:
            var out = Set(numbers.map(String.init))
            if let h = peakHour {
                out.insert(String(h))
                let twelve = h % 12
                out.insert(String(twelve == 0 ? 12 : twelve))
            }
            return out
        }
    }
}

/// One filled copy slot. `kind` stays a raw string on the wire so a model
/// that invents a card drops that entry instead of sinking the whole decode;
/// the resolver joins copy to the manifest and template-fills any gap.
struct CardCopy: Codable, Equatable {
    var kind: String        // CardKind.rawValue
    var title: String       // <= 6 words (lint allows 8)
    var caption: String     // <= 30 words (lint allows 40); essay: 90-120 (lint allows 140)
}

/// The identity-label closer (0045): Wrapped's most-shared card, done safely.
/// The model picks from this list verbatim; Swift owns the art. Raw values are
/// the display strings, so the schema enum and the card face share one source.
enum Archetype: String, Codable, CaseIterable {
    case midnightScroller = "Midnight Scroller"
    case morningChecker   = "Morning Checker"
    case boredomArtist    = "Boredom Artist"
    case creatureOfHabit  = "Creature of Habit"
    case freeSpirit       = "Free Spirit"
    case repeatCustomer   = "Repeat Customer"
    case weekendWarrior   = "Weekend Warrior"
    case theGhost         = "The Ghost"
    case oneAppWonder     = "One App Wonder"
    case channelSurfer    = "Channel Surfer"
    case theRegular       = "The Regular"

    var symbol: String {
        switch self {
        case .midnightScroller: "moon.stars.fill"
        case .morningChecker:   "sunrise.fill"
        case .boredomArtist:    "paintpalette.fill"
        case .creatureOfHabit:  "repeat.circle.fill"
        case .freeSpirit:       "wind"
        case .repeatCustomer:   "arrow.uturn.left.circle.fill"
        case .weekendWarrior:   "calendar.badge.clock"
        case .theGhost:         "eye.slash.fill"
        case .oneAppWonder:     "1.circle.fill"
        case .channelSurfer:    "square.grid.3x3.fill"
        case .theRegular:       "cup.and.saucer.fill"
        }
    }
}

extension Int {
    /// 22 → "10pm". The card faces and the template copy speak the same clock,
    /// and the numeral matches the 12-hour conversions the lint allows.
    var twelveHourLabel: String {
        let twelve = self % 12
        return "\(twelve == 0 ? 12 : twelve)\(self < 12 ? "am" : "pm")"
    }
}

/// A complete, renderable deck: the manifest joined with copy, every slot
/// filled. `build` is the one entry point — an AI review with card slots, an
/// AI review without them, and the template floor all come out as a full deck,
/// so the carousel never renders a hole.
struct CardDeck: Codable, Equatable {
    var weekEnding: String
    var manifest: [CardManifestEntry]
    var copy: [CardCopy]
    var archetype: Archetype

    /// The copy for one manifest entry (they share an index by construction).
    func copy(for entry: CardManifestEntry) -> CardCopy? {
        copy.first { $0.kind == entry.kind.rawValue }
    }

    /// The all-template deck: the lab's baseline, and the last resort for
    /// rendering something already on disk.
    ///
    /// **Not reachable from generation since 0056.** See `build`.
    static func template(for digest: WeeklyDigest) -> CardDeck {
        let manifest = CardComposer.manifest(for: digest)
        let fallback = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        return CardDeck(weekEnding: digest.weekEnding, manifest: manifest,
                        copy: fallback.copy, archetype: fallback.archetype)
    }

    /// The deck a generation may store, or nil when the model did not fill every
    /// manifested slot (0056).
    ///
    /// This used to patch missing slots from `TemplateWriter.deckCopy`, and that
    /// was the subtlest version of the problem 0056 exists to remove: a model
    /// that returned nothing usable produced a carousel byte-identical to the
    /// offline floor while `StoredReview.writer` named the model. A successful
    /// run and a failed one looked the same — 0053 hit exactly this with
    /// `deckMode` off and could only tell by diffing against a template run.
    ///
    /// An incomplete deck is now an incomplete generation. The archetype keeps
    /// its deterministic fallback: it is a *classification* of the week's own
    /// numbers, not copy the model was asked to write, so falling back to the
    /// computed pick hides nothing.
    static func build(digest: WeeklyDigest, review: WeeklyReview) -> CardDeck? {
        let manifest = CardComposer.manifest(for: digest)
        var copy: [CardCopy] = []
        for entry in manifest {
            // Extra model cards (never asked for) drop; missing ones fail.
            guard let written = review.cards?.first(where: { $0.kind == entry.kind.rawValue }),
                  !written.title.isEmpty, !written.caption.isEmpty
            else { return nil }
            copy.append(written)
        }
        // An archetype outside the closed list is treated as not chosen —
        // the deterministic pick stands in. The enum is the guardrail.
        let archetype = review.archetype.flatMap(Archetype.init(rawValue:))
            ?? TemplateWriter.deckCopy(for: digest, manifest: manifest).archetype
        return CardDeck(weekEnding: digest.weekEnding, manifest: manifest,
                        copy: copy, archetype: archetype)
    }

    /// The deck for a review that is **already stored**, which is a display
    /// concern rather than a generation one: the copy passed `build` when it was
    /// written, and a reader looking at last week's cards should never be shown
    /// a hole because a slot has since gone missing. Pre-0056 stored weeks, whose
    /// slots may have been template-filled at write time, render through here.
    static func render(digest: WeeklyDigest, review: WeeklyReview) -> CardDeck {
        build(digest: digest, review: review) ?? template(for: digest)
    }
}
