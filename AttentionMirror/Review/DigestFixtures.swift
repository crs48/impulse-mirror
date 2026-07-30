import Foundation

/// Anchors bundle lookups to the app binary's bundle, so fixture and prompt
/// loading works identically from the app and from the hosted test target.
private final class ReviewBundleToken {}

/// The lab's hand-authored digests (0040), checked into the repo so every
/// prompt A/B is byte-reproducible. Hand-authored beats seeded-random here
/// (contrast `DemoSeed`): edge cases must be designed, not sampled.
enum DigestFixtures {
    /// The lab picker's display sections (0046). Names double as bundle
    /// resource names.
    static let families: [(title: String, names: [String])] = [
        // The freeform family: one question, spoken freeform answers, no
        // taxonomy. The primary content-testing set after the simplification.
        // freeform-scattered-week (0049) is the coherence stress test:
        // false starts, run-ons and dangling antecedents over a
        // perfectly coherent skeleton of numbers.
        ("Freeform", ["freeform-week", "freeform-terse-week",
                      "freeform-essay-week", "freeform-scattered-week"]),
        // The saga (0046): one persona, four connected weeks with complete
        // logs, run as one chained arc by the lab's saga mode. Fixtures
        // carry only their own week; past reviews are generated live.
        ("Saga", sagaNames),
        // The structured originals: still exercise the floor, the lint, and
        // the repetition pair.
        ("Structured", ["heavy-week", "light-week", "big-change",
                        "steady-week", "steady-week-2",
                        "first-week", "thin-week", "short-answers-week"]),
        // The injection defenses.
        ("Adversarial", ["absurd-week", "hostile-labels"]),
    ]

    /// Oldest first — the order the saga run executes them (0046).
    static let sagaNames = ["saga-week-1", "saga-week-2",
                            "saga-week-3", "saga-week-4"]

    /// Flat list, in lab display order.
    static let names = families.flatMap(\.names)

    static var bundle: Bundle { Bundle(for: ReviewBundleToken.self) }

    static func load(_ name: String) throws -> WeeklyDigest {
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile,
                             userInfo: [NSFilePathErrorKey: "\(name).json"])
        }
        return try JSONDecoder().decode(WeeklyDigest.self, from: Data(contentsOf: url))
    }

    /// Every fixture, in order. Throws on the first missing or malformed file
    /// so a broken fixture fails loudly in tests rather than vanishing from
    /// the lab picker.
    static func all() throws -> [(name: String, digest: WeeklyDigest)] {
        try names.map { ($0, try load($0)) }
    }
}
