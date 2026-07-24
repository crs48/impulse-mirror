import Foundation

/// Anchors bundle lookups to the app binary's bundle, so fixture and prompt
/// loading works identically from the app and from the hosted test target.
private final class ReviewBundleToken {}

/// The lab's hand-authored digests (0040): eight archetypal weeks (the steady
/// pair is two files), checked into the repo so every prompt A/B is
/// byte-reproducible. Hand-authored beats seeded-random here (contrast
/// `DemoSeed`): edge cases must be designed, not sampled.
enum DigestFixtures {
    /// In lab display order. Names double as bundle resource names.
    static let names = [
        // The freeform family: one question, spoken freeform answers, no
        // taxonomy. The primary content-testing set after the simplification.
        "freeform-week", "freeform-terse-week", "freeform-essay-week",
        // The structured originals: still exercise the floor, the lint, the
        // repetition pair, and the injection defenses.
        "heavy-week", "light-week", "big-change",
        "steady-week", "steady-week-2",
        "first-week", "thin-week", "chip-only-week",
        "absurd-week", "hostile-labels",
    ]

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
