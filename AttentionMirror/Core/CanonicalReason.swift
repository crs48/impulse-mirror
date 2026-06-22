import Foundation

/// A fixed canonical taxonomy of reasons (0003). Custom/free-text reasons map
/// into this set so the mirror can aggregate ("Bored" across all phrasings) while
/// preserving the user's exact words on the button. Also powers archetypes (0007)
/// and journal themes (0012).
struct CanonicalReason: Identifiable, Hashable {
    let key: String      // stable id, e.g. "bored"
    let label: String    // display, e.g. "Bored"
    let symbol: String

    var id: String { key }

    static let catalog: [CanonicalReason] = [
        .init(key: "bored",     label: "Bored",                symbol: "zzz"),
        .init(key: "seeking",   label: "Looking something up", symbol: "magnifyingglass"),
        .init(key: "habit",     label: "Habit / autopilot",    symbol: "repeat"),
        .init(key: "avoidance", label: "Avoiding something",   symbol: "arrow.uturn.left"),
        .init(key: "lonely",    label: "Lonely",               symbol: "person"),
        .init(key: "anxious",   label: "Anxious",              symbol: "wind"),
        .init(key: "tired",     label: "Tired / winding down", symbol: "moon"),
        .init(key: "connect",   label: "Connecting",           symbol: "bubble.left.and.bubble.right"),
        .init(key: "desire",    label: "Genuinely want to",    symbol: "checkmark"),
        .init(key: "notification", label: "Got a notification", symbol: "bell"),
        .init(key: "break",     label: "Taking a break",       symbol: "cup.and.saucer"),
        .init(key: "checking",  label: "Checking in",          symbol: "clock.arrow.circlepath"),
        .init(key: "other",     label: "Something else",       symbol: "ellipsis"),
    ]

    static func named(_ key: String) -> CanonicalReason {
        catalog.first { $0.key == key } ?? .init(key: key, label: key.capitalized, symbol: "tag")
    }
}
