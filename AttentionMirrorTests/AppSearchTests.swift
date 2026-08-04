import XCTest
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
