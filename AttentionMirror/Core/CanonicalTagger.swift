import Foundation

/// Maps free-text reasons / journal snippets to a canonical reason key — entirely
/// on-device, **no AI** (0024). An exact-label match, then keyword heuristics. (The
/// old on-device word-embedding tier was dropped with the AI removal; per-node
/// keyword routing in the dialogue trees does the finer-grained work now, and is the
/// seam where a future *paid* AI could route free text.) This still runs to stamp
/// `Attempt.canonicalKey` so the mirror aggregates.
enum CanonicalTagger {

    private static let keywords: [String: [String]] = [
        "bored":     ["bored", "boring", "restless", "nothing to do", "kill time"],
        "anxious":   ["anxious", "anxiety", "stress", "stressed", "worried", "nervous", "overwhelm"],
        "lonely":    ["lonely", "alone", "isolated", "miss "],
        "avoidance": ["avoid", "procrastin", "putting off", "don't want", "dont want", "escape", "distract"],
        "habit":     ["habit", "automatic", "autopilot", "reflex", "mindless", "just because"],
        "tired":     ["tired", "exhausted", "wind down", "winding down", "in bed", "sleep", "late night"],
        "seeking":   ["look up", "looking", "search", "find", "check ", "information", "news", "research"],
        "connect":   ["friend", "message", "talk", "connect", "reply", "text ", "see what"],
        "desire":    ["want to", "enjoy", "fun", "genuinely", "like to", "treat"],
    ]

    /// Returns a canonical key for the given text.
    static func tag(_ text: String) -> String {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return "other" }

        // 1. exact canonical label / key match.
        for c in CanonicalReason.catalog where c.key != "other" {
            if lower == c.key || lower == c.label.lowercased() { return c.key }
        }
        // 2. keyword heuristics.
        for (key, words) in keywords where words.contains(where: { lower.contains($0) }) {
            return key
        }
        return "other"
    }
}
