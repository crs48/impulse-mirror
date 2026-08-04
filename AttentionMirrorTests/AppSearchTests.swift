import XCTest
#if canImport(UIKit)
import UIKit
#endif
@testable import AttentionMirror

/// The add screen's search, pinned (0061). At 33 apps ranking barely matters;
/// at ~200 it is the difference between finding an app and scrolling past it.
final class AppSearchTests: XCTestCase {

    private func ranked(_ names: [String], _ query: String) -> [String] {
        AppSearch.rank(names.filter { AppSearch.matches($0, query) }, key: { $0 }, for: query)
    }

    /// The validation checklist's own example: a prefix match must beat a
    /// mid-string one, or "mess" surfaces Facebook Messenger above Messenger.
    func testPrefixMatchesOutrankContainedOnes() {
        XCTAssertEqual(ranked(["Facebook Messenger", "Messenger"], "mess"),
                       ["Messenger", "Facebook Messenger"])
    }

    func testFindsAnAppFromAShortPrefix() {
        XCTAssertEqual(ranked(["Reddit", "Roblox", "Royal Match"], "rob"), ["Roblox"])
    }

    /// Ties keep catalog order, which is hand-ordered by prominence — see
    /// `AppSearch.rank`. Alphabetical would be the neutral-looking wrong answer.
    func testTiesKeepCatalogOrder() {
        XCTAssertEqual(ranked(["Tumblr", "TikTok", "Threads"], "t"),
                       ["Tumblr", "TikTok", "Threads"])
    }

    /// The collision the expanded catalog created: Instacart and Instagram are
    /// both prefix matches for "insta", and alphabetical put the wrong one first.
    @MainActor
    func testProminenceBeatsAlphabeticalOnACollision() {
        let names = SchemeRegistry.known.map(\.name)
        XCTAssertEqual(ranked(names, "insta").first, "Instagram")
    }

    func testSearchIsCaseInsensitiveInBothDirections() {
        XCTAssertEqual(ranked(["Spotify"], "SPOT"), ["Spotify"])
        XCTAssertEqual(ranked(["ESPN"], "espn"), ["ESPN"])
    }

    func testNoMatchesIsEmptyRatherThanEverything() {
        XCTAssertTrue(ranked(["Reddit", "Slack"], "zzz").isEmpty)
    }

    /// The real catalog, so the test fails if an entry is renamed into a
    /// collision that makes a common query ambiguous.
    @MainActor
    func testTheShippedCatalogIsSearchable() {
        let names = SchemeRegistry.known.map(\.name)
        XCTAssertEqual(ranked(names, "redd").first, "Reddit")
        XCTAssertEqual(ranked(names, "insta").first, "Instagram")
        XCTAssertEqual(ranked(names, "slac").first, "Slack")
    }
}

/// The catalog's iconography (0061). Symbols are the design, so a blank row is
/// a visible defect, not a cosmetic one.
final class CatalogSymbolTests: XCTestCase {

    @MainActor
    func testEveryEntryHasItsOwnSymbol() {
        let symbols = SchemeRegistry.known.map(\.symbol)
        XCTAssertFalse(symbols.contains(""), "an entry shipped with no symbol")
        // Distinct, so the list is scannable rather than 190 identical glyphs.
        XCTAssertEqual(Set(symbols).count, symbols.count,
                       "two apps share a symbol: \(Dictionary(grouping: symbols, by: { $0 }).filter { $0.value.count > 1 }.keys)")
    }

    /// Names are validated against the SDK at authoring time, but availability
    /// floors are not machine-checkable offline. This proves the net works:
    /// whatever the OS version, resolution yields something renderable.
    @MainActor
    func testASymbolAlwaysResolvesToSomethingRenderable() throws {
        #if canImport(UIKit)
        for entry in SchemeRegistry.known {
            let name = SchemeRegistry.symbol(for: entry)
            XCTAssertNotNil(UIImage(systemName: name),
                            "\(entry.name) resolved to an unrenderable symbol: \(name)")
        }
        #endif
    }

    @MainActor
    func testEveryCategoryFallbackIsItselfRenderable() throws {
        #if canImport(UIKit)
        for category in SchemeRegistry.Category.allCases {
            XCTAssertNotNil(UIImage(systemName: category.fallbackSymbol),
                            "\(category) has an unrenderable fallback")
        }
        #endif
    }
}

/// The catalog's identity keys (0061). `TrackedAppsView` keys its rows by app
/// name, so a duplicate name silently drops a row from the picker.
final class CatalogIdentityTests: XCTestCase {

    @MainActor
    func testAppNamesAreUnique() {
        let names = SchemeRegistry.known.map(\.name)
        XCTAssertEqual(Set(names).count, names.count,
                       "two catalog entries share a name, which collides their row id")
    }

    /// Schemes may be empty by design once the device run marks an app
    /// linkless, so nothing may key on them. This is the test that would have
    /// caught the picker keying rows by scheme.
    @MainActor
    func testNothingBreaksWhenAnEntryHasNoScheme() {
        let entries = SchemeRegistry.known
        // Entry.id already falls back to the name; two schemeless entries must
        // still be distinguishable.
        let a = SchemeRegistry.Entry(name: "A", scheme: "", symbol: "app.dashed", category: .games)
        let b = SchemeRegistry.Entry(name: "B", scheme: "", symbol: "app.dashed", category: .games)
        XCTAssertNotEqual(a.id, b.id, "two schemeless entries collided on id")
        XCTAssertFalse(entries.isEmpty)
    }
}

/// The add screen's sectioning, over the real catalog (0061). Written after
/// "I searched Claude and nothing came up" — a question the tests could not
/// answer at the time, because the grouping lived inside a SwiftData view.
final class CatalogSectionsTests: XCTestCase {

    private struct Row { let name: String; let isTracked: Bool }

    @MainActor
    private func sections(query: String, tracked: Set<String> = [])
        -> [(title: String, rows: [Row])] {
        let byName = Dictionary(uniqueKeysWithValues:
            SchemeRegistry.known.map { ($0.name, $0.category.title) })
        let rows = SchemeRegistry.known.map { Row(name: $0.name, isTracked: tracked.contains($0.name)) }
        return AppSearch.sections(rows, name: \.name, isTracked: \.isTracked,
                                  category: { byName[$0.name] },
                                  categoryOrder: SchemeRegistry.grouped.map { $0.category.title },
                                  query: query)
    }

    @MainActor
    func testSearchingForAnAIAppFindsIt() {
        let out = sections(query: "claude")
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out.first?.title, "Results")
        XCTAssertEqual(out.first?.rows.map(\.name), ["Claude"])
    }

    @MainActor
    func testSearchIsCaseInsensitiveAndPartial() {
        XCTAssertEqual(sections(query: "CLAUDE").first?.rows.map(\.name), ["Claude"])
        XCTAssertTrue(sections(query: "clau").first?.rows.map(\.name).contains("Claude") ?? false)
    }

    @MainActor
    func testEveryCatalogAppIsReachableByItsOwnName() {
        for entry in SchemeRegistry.known {
            let found = sections(query: entry.name).first?.rows.map(\.name) ?? []
            XCTAssertTrue(found.contains(entry.name), "\(entry.name) is unsearchable")
        }
    }

    @MainActor
    func testBrowsingShowsEveryAppExactlyOnce() {
        let out = sections(query: "", tracked: ["Reddit"])
        let all = out.flatMap { $0.rows.map(\.name) }
        XCTAssertEqual(Set(all).count, all.count, "an app appears in two sections")
        XCTAssertEqual(Set(all).count, SchemeRegistry.known.count, "an app is missing entirely")
        XCTAssertEqual(out.first?.title, "Tracked")
    }
}
