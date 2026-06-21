import Foundation
import NaturalLanguage

/// Maps free-text reasons / journal snippets to a canonical reason key — entirely
/// on-device (0003's tagging ladder). The MVP uses keyword heuristics + on-device
/// word embeddings (`NaturalLanguage`); a Foundation Models rung (iOS 26) can be
/// added later without changing call sites.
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
        // 3. on-device embedding nearest-neighbor (best effort).
        if let emb = NLEmbedding.wordEmbedding(for: .english) {
            let token = lower.split(separator: " ").first.map(String.init) ?? lower
            var best: (key: String, dist: Double)?
            for c in CanonicalReason.catalog where c.key != "other" {
                let d = emb.distance(between: token, and: c.key)
                if d > 0, best == nil || d < best!.dist { best = (c.key, d) }
            }
            if let best, best.dist < 1.1 { return best.key }
        }
        return "other"
    }
}
