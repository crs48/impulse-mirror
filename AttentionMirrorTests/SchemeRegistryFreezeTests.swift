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

    /// Every key ever shipped, pinned to the scheme it was minted for, in registry
    /// order. The key half NEVER changes; the scheme half may change on a real
    /// scheme drift — edit the pair here in the same commit, consciously. Pinning
    /// the pair (not just the key set) is what catches a key *swap* between two
    /// entries, which would rebind users' automations to the wrong apps while
    /// leaving the set of keys intact.
    private static let frozenBindings: [(key: String, scheme: String)] = [
        ("instagram", "instagram://"), ("tiktok", "tiktok://"), ("x", "twitter://"),
        ("reddit", "reddit://"), ("facebook", "fb://"), ("threads", "barcelona://"),
        ("snapchat", "snapchat://"), ("pinterest", "pinterest://"),
        ("linkedin", "linkedin://"), ("tumblr", "tumblr://"), ("bereal", "bereal://"),
        ("youtube", "youtube://"), ("netflix", "nflx://"), ("twitch", "twitch://"),
        ("disney-plus", "disneyplus://"), ("hulu", "hulu://"), ("spotify", "spotify://"),
        ("whatsapp", "whatsapp://"), ("messenger", "fb-messenger://"),
        ("telegram", "tg://"), ("discord", "discord://"), ("slack", "slack://"),
        ("imessage", "sms://"),
        ("apple-news", "applenews://"), ("substack", "substack://"),
        ("medium", "medium://"),
        ("amazon", "com.amazon.mobile.shopping://"), ("ebay", "ebay://"),
        ("temu", "temu://"), ("shein", "shein://"),
        ("tinder", "tinder://"), ("hinge", "hinge://"), ("bumble", "bumble://"),
    ]

    private static var frozenKeys: [String] { frozenBindings.map(\.key) }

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

    func testKeysAreStillBoundToTheirApps() {
        for (key, scheme) in Self.frozenBindings {
            XCTAssertEqual(SchemeRegistry.entry(forKey: key)?.scheme, scheme,
                           "Key '\(key)' no longer pairs with scheme '\(scheme)'. If this " +
                           "is a real scheme drift, update the scheme half of this pair in " +
                           "the same commit. If you moved or reused the key on a different " +
                           "app, stop: that swaps which app users' automations intercept.")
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
