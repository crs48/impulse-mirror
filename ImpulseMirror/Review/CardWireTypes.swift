import Foundation

/// The card-era wire and document types — WITHOUT the deck (0080 swap).
///
/// The wrapped card review is retired: `CardDeck` (the manifest-copy join),
/// `WrappedReviewView`, the card faces, the template deck floor, and the
/// deterministic archetype pick are all gone, and the wake generates no
/// weekly review. What survives in this file is narrower than it looks:
///
/// - `DocumentGoldenTests` ↔ `lab/tools/conformance.ts` is a two-sided drift
///   ratchet over the model-facing document and request body, and those
///   goldens render the Cards and Archetypes blocks and decode a review with
///   card slots. The ratchet's rule is "both sides move together or neither
///   moves" — and moving the TS bench off deck mode is a WP10 decision with
///   Chris, not a side effect of this deletion.
/// - So the DOCUMENT contract keeps compiling: these types,
///   `CardComposer.manifest`, `DigestDocument.render(_:manifest:)`, and
///   `OpenRouterClient`'s deck schema stay exactly as the goldens pin them.
///
/// Nothing constructs a deck from these types any more; when WP10 retires the
/// bench's deck mode, this file goes with it.
enum CardKind: String, Codable, CaseIterable {
    case essay          // hero: the week in 90-120 words, one screen
    case topApp         // apps[0] stat card ("Main Character")
    case clock          // peak-hour card ("The Witching Hour")
    case ownWords       // one verbatim quote from the week's reflections
    case archetype      // closed-enum identity label (the closer)
}

/// One card the composer selected, with every numeral its copy may use.
/// Rides at the end of the model-facing document (the Cards block), which is
/// what the goldens pin.
struct CardManifestEntry: Codable, Equatable {
    var kind: CardKind
    var app: String?        // topApp
    var peakHour: Int?      // clock
    var numbers: [Int]
}

/// One filled copy slot, as the wire carries it. `kind` stays a raw string so
/// a model that invents a card drops that entry instead of sinking the whole
/// decode (`OpenRouterClient.decodeReview` pins this).
struct CardCopy: Codable, Equatable {
    var kind: String        // CardKind.rawValue
    var title: String
    var caption: String
}

/// The closed archetype list (0045). Retired as a product surface (0080);
/// still rendered verbatim into the document's Archetypes block, which the
/// goldens pin. Raw values are the display strings.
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
}

extension Int {
    /// 22 → "10pm". `TemplateWriter`'s noticing line still speaks this clock,
    /// and the numeral matches the 12-hour conversions the lint allows.
    var twelveHourLabel: String {
        let twelve = self % 12
        return "\(twelve == 0 ? 12 : twelve)\(self < 12 ? "am" : "pm")"
    }
}
