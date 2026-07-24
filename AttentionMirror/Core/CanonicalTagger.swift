import Foundation
import NaturalLanguage

/// Maps free-text reasons / journal snippets to a canonical reason key — entirely
/// on-device. Now embedding-first (0037): `NLEmbedding.sentenceEmbedding` scores the
/// text against a short anchor phrase per canonical bucket and takes the nearest, so
/// paraphrases the old keyword list missed ("couldn't switch my brain off" → anxious)
/// still land. Exact-label match still short-circuits, and the keyword heuristic is
/// kept as a fallback for when the embedding model is unavailable or unconfident.
/// No network, no paid AI. As of 0045 the canonical tag isn't stored on the model;
/// this now backs only the DEBUG tagger test screen (`TaggerTestView`).
enum CanonicalTagger {

    /// A short descriptor per canonical key. Embeddings compare the reflection to these.
    private static let anchors: [(key: String, text: String)] = [
        ("bored",     "I'm bored and restless with nothing to do"),
        ("anxious",   "I feel anxious, stressed, or worried and can't settle"),
        ("lonely",    "I feel lonely, alone, or isolated"),
        ("avoidance", "I'm avoiding something or procrastinating to escape a task"),
        ("habit",     "I opened it automatically, out of habit, without thinking"),
        ("tired",     "I'm tired and winding down in bed before sleep"),
        ("seeking",   "I'm looking for specific information or news"),
        ("connect",   "I want to talk to or message a friend"),
        ("desire",    "I genuinely want to and enjoy it"),
    ]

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

    /// Loaded once. nil if on-device sentence embeddings aren't available for English.
    private static let embedding = NLEmbedding.sentenceEmbedding(for: .english)

    /// Embeddings only *fill gaps* (they don't override keywords), and even then only
    /// when the nearest anchor is at least this much closer than the runner-up. An
    /// absolute distance cutoff was the wrong tool — NL cosine distances sit high
    /// (>1) even for related text — so we use the *margin* between top-two instead.
    /// Tunable; the test screen surfaces nearest/margin to calibrate.
    static let minMargin: Double = 0.03

    /// Force the on-device embedding model to load off the main thread. The first
    /// `NLEmbedding.sentenceEmbedding` access pays the model-load cost; calling this
    /// from a detached task when a reflection screen appears means the `tag()` at save
    /// time reads an already-loaded model instead of hitching the main actor (0037).
    static func prewarm() { _ = embedding }

    /// Returns a canonical key for the given text.
    static func tag(_ text: String) -> String { classify(text).key }

    /// The classification with its provenance — for the tag test screen and analysis.
    struct Classification: Sendable {
        let key: String          // the bucket we assigned
        let via: String          // "exact" | "keyword" | "embedding" | "other" | "empty"
        let nearest: String?     // nearest embedding anchor (even if not chosen)
        let distance: Double?    // its cosine distance
        let margin: Double?      // gap to the runner-up anchor (embedding gap-fill only)
    }

    static func classify(_ text: String) -> Classification {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return .init(key: "other", via: "empty", nearest: nil, distance: nil, margin: nil) }

        // 1. Exact canonical label / key match — unambiguous.
        for c in CanonicalReason.catalog where c.key != "other" {
            if lower == c.key || lower == c.label.lowercased() {
                return .init(key: c.key, via: "exact", nearest: c.key, distance: 0, margin: nil)
            }
        }

        // 2. Keyword heuristic — precise, so it wins over the fuzzier embedding.
        if let kw = keywordKey(lower) {
            return .init(key: kw, via: "keyword", nearest: nil, distance: nil, margin: nil)
        }

        // 3. Embedding fills the gap (entries keywords didn't catch): take the nearest
        //    anchor, but only if it's clearly ahead of the runner-up.
        if let embedding {
            let scored = anchors
                .map { (key: $0.key, dist: embedding.distance(between: lower, and: $0.text)) }
                .sorted { $0.dist < $1.dist }
            if let first = scored.first {
                let margin = (scored.dropFirst().first?.dist ?? .infinity) - first.dist
                let confident = margin >= minMargin
                return .init(key: confident ? first.key : "other",
                             via: confident ? "embedding" : "other",
                             nearest: first.key, distance: first.dist, margin: margin)
            }
        }

        return .init(key: "other", via: "other", nearest: nil, distance: nil, margin: nil)
    }

    private static func keywordKey(_ lower: String) -> String? {
        for (key, words) in keywords where words.contains(where: { lower.contains($0) }) { return key }
        return nil
    }
}
