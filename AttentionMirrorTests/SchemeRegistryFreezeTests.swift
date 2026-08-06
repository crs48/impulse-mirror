import XCTest
@testable import AttentionMirror

/// The catalog-key freeze (0061). `SchemeRegistry.Entry.key` is the value stored
/// inside users' Shortcuts automations (via `TargetAppEntity.id`) and on
/// `Target.catalogKey` — a persistent contract nothing in the build can protect.
/// This test is the tripwire: it hardcodes every key ever shipped, so *changing or
/// removing* one fails CI with an explanation instead of silently orphaning every
/// automation bound to it.
///
/// **Adding** an app is fine: add its key to `frozenKeys` in the same commit.
/// **Renaming** an app changes `name` only — the key is a historical token and
/// staying stale is correct ("x" keeps its key whatever X is called next).
final class SchemeRegistryFreezeTests: XCTestCase {

    /// Every key ever shipped, in registry order. Grows; never shrinks or mutates.
    private static let frozenKeys = [
        "instagram", "tiktok", "x", "reddit", "facebook", "threads", "snapchat",
        "pinterest", "linkedin", "tumblr", "bereal",
        "youtube", "netflix", "twitch", "disney-plus", "hulu", "spotify",
        "whatsapp", "messenger", "telegram", "discord", "slack", "imessage",
        "apple-news", "substack", "medium",
        "amazon", "ebay", "temu", "shein",
        "tinder", "hinge", "bumble",
    ]

    func testEveryShippedKeyIsStillPresentAndUnchanged() {
        let live = Set(SchemeRegistry.known.map(\.key))
        for key in Self.frozenKeys {
            XCTAssertTrue(live.contains(key),
                          "Frozen key '\(key)' is missing from SchemeRegistry. Keys are " +
                          "write-once: they live inside users' automations, and removing or " +
                          "renaming one silently breaks every binding. Restore it (renaming " +
                          "the app touches `name` only, never `key`).")
        }
    }

    func testNewEntriesAreRegisteredInTheFreeze() {
        let frozen = Set(Self.frozenKeys)
        for entry in SchemeRegistry.known {
            XCTAssertTrue(frozen.contains(entry.key),
                          "Entry '\(entry.name)' has key '\(entry.key)' that is not in " +
                          "frozenKeys. New apps are welcome — append the key to frozenKeys " +
                          "in the same commit to place it under the freeze.")
        }
    }

    func testKeysAreUniqueAndSlugShaped() {
        let keys = SchemeRegistry.known.map(\.key)
        XCTAssertEqual(keys.count, Set(keys).count, "catalog keys must be unique")
        for key in keys {
            XCTAssertFalse(key.isEmpty)
            XCTAssertTrue(key.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" },
                          "'\(key)' — keys are lowercase slugs (letters, digits, hyphens)")
        }
    }

    func testKeyLookupsRoundTrip() {
        for entry in SchemeRegistry.known {
            XCTAssertEqual(SchemeRegistry.entry(forKey: entry.key)?.name, entry.name)
            XCTAssertEqual(SchemeRegistry.key(forScheme: entry.scheme), entry.key)
        }
        XCTAssertNil(SchemeRegistry.entry(forKey: "no-such-app"))
        XCTAssertNil(SchemeRegistry.key(forScheme: "customapp://"),
                     "a grandfathered custom scheme has no catalog key")
    }
}
