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
    ///
    /// Note this can only fail on a runtime where a symbol is genuinely
    /// missing — on a current simulator every catalog name resolves and the
    /// fallback branch is never taken. The assertion below is the guard on the
    /// *net*; `testEveryCatalogSymbolResolvesUnfallenBack` is the guard on the
    /// authored names themselves.
    @MainActor
    func testASymbolAlwaysResolvesToSomethingRenderable() throws {
        #if canImport(UIKit)
        for entry in SchemeRegistry.known {
            let name = SchemeRegistry.displaySymbol(entry.symbol,
                                                    fallback: entry.category.fallbackSymbol)
            XCTAssertNotNil(UIImage(systemName: name),
                            "\(entry.name) resolved to an unrenderable symbol: \(name)")
        }
        #endif
    }

    /// The authored name, before the net catches anything. A symbol that has
    /// been renamed or removed still *renders* — as its category's fallback —
    /// so the test above stays green while the catalog quietly loses its
    /// hand-picked iconography. This is what notices.
    @MainActor
    func testEveryCatalogSymbolResolvesUnfallenBack() throws {
        #if canImport(UIKit)
        let fallenBack = SchemeRegistry.known.filter {
            UIImage(systemName: $0.symbol) == nil
        }
        XCTAssertTrue(fallenBack.isEmpty,
                      "authored symbols no longer in SF Symbols: "
                      + fallenBack.map { "\($0.name) (\($0.symbol))" }.joined(separator: ", "))
        #endif
    }

    @MainActor
    func testEveryCategoryFallbackIsItselfRenderable() throws {
        #if canImport(UIKit)
        for category in SchemeRegistry.Category.allCases {
            XCTAssertNotNil(UIImage(systemName: category.fallbackSymbol),
                            "\(category) has an unrenderable fallback")
        }
        // The grandfathered rows have no category, so their fallback is
        // hard-coded and needs the same guarantee.
        XCTAssertNotNil(UIImage(systemName: "app"),
                        "the grandfathered fallback is unrenderable")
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
        let a = SchemeRegistry.Entry(name: "A", scheme: "", verifiedOn: "", symbol: "app.dashed", category: .games)
        let b = SchemeRegistry.Entry(name: "B", scheme: "", verifiedOn: "", symbol: "app.dashed", category: .games)
        XCTAssertNotEqual(a.id, b.id, "two schemeless entries collided on id")
        XCTAssertFalse(entries.isEmpty)
    }
}

/// The add screen's sectioning, over the real catalog (0061). Written after
/// "I searched Claude and nothing came up" — a question the tests could not
/// answer at the time, because the grouping lived inside a SwiftData view.
final class CatalogSectionsTests: XCTestCase {

    private struct Row { let name: String }

    @MainActor
    private func sections(query: String) -> [(title: String, rows: [Row])] {
        AppSearch.sections(SchemeRegistry.known.map { Row(name: $0.name) },
                           name: \.name, query: query)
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

    // MARK: - Alphabetical browsing (2026-08-04, the App Library shape)

    @MainActor
    func testBrowsingShowsEveryAppExactlyOnce() {
        let all = sections(query: "").flatMap { $0.rows.map(\.name) }
        XCTAssertEqual(Set(all).count, all.count, "an app appears in two sections")
        XCTAssertEqual(Set(all).count, SchemeRegistry.known.count, "an app is missing")
    }

    @MainActor
    func testSectionsAreLettersInOrderWithHashLast() {
        let titles = sections(query: "").map(\.title)
        XCTAssertEqual(titles, titles.sorted { a, b in
            if a == "#" { return false }
            if b == "#" { return true }
            return a < b
        }, "sections are not in A-Z order with # last")
        for title in titles where title != "#" {
            XCTAssertEqual(title.count, 1)
            XCTAssertTrue(title.first!.isUppercase)
        }
    }

    @MainActor
    func testEveryRowSitsUnderItsOwnInitial() {
        for section in sections(query: "") {
            for row in section.rows {
                XCTAssertEqual(AppSearch.indexLetter(row.name), section.title,
                               "\(row.name) is filed under \(section.title)")
            }
        }
    }

    /// "8 Ball Pool" and "9GAG" have no letter to file under.
    func testNonLetterNamesFileUnderHash() {
        XCTAssertEqual(AppSearch.indexLetter("8 Ball Pool"), "#")
        XCTAssertEqual(AppSearch.indexLetter("9GAG"), "#")
        XCTAssertEqual(AppSearch.indexLetter("eBay"), "E")
    }

    @MainActor
    func testRowsWithinASectionAreAlphabetical() {
        for section in sections(query: "") {
            let names = section.rows.map(\.name)
            XCTAssertEqual(names, names.sorted {
                $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
            }, "section \(section.title) is unsorted")
        }
    }
}

/// Scheme verification (0061). A scheme is a claim about the world that decays:
/// apps update and rename them, and nothing tells us. So the catalog records
/// *when* each was last seen to work, and the rule is mechanical rather than
/// remembered.
final class SchemeVerificationTests: XCTestCase {

    /// The merge gate, as a test. An unverified scheme is a dead button
    /// wearing a working one's clothes; ship no scheme instead.
    @MainActor
    func testEveryShippedSchemeHasAVerificationDate() {
        let unverified = SchemeRegistry.known
            .filter { !$0.scheme.isEmpty && $0.verifiedOn.isEmpty }
            .map(\.name)
        XCTAssertTrue(unverified.isEmpty,
                      "these ship a scheme nobody has confirmed: \(unverified)")
    }

    @MainActor
    func testNoDateWithoutASchemeToVerify() {
        let orphaned = SchemeRegistry.known
            .filter { $0.scheme.isEmpty && !$0.verifiedOn.isEmpty }
            .map(\.name)
        XCTAssertTrue(orphaned.isEmpty, "verified, but shipping no scheme: \(orphaned)")
    }

    @MainActor
    func testVerificationDatesAreISOAndPlausible() {
        for entry in SchemeRegistry.known where !entry.verifiedOn.isEmpty {
            XCTAssertEqual(entry.verifiedOn.count, 10, "\(entry.name): \(entry.verifiedOn)")
            XCTAssertNotNil(try? Date(entry.verifiedOn + "T00:00:00Z", strategy: .iso8601),
                            "\(entry.name) has an unparseable date: \(entry.verifiedOn)")
        }
    }

    /// Nothing ships schemeless (Ananta, 2026-08-05). An entry is a promise
    /// that tapping "Open" opens something; an app whose scheme nobody has
    /// found is a line in the wishlist comment, not a row in the picker.
    @MainActor
    func testNothingShipsWithoutAScheme() {
        let schemeless = SchemeRegistry.known.filter { $0.scheme.isEmpty }.map(\.name)
        XCTAssertTrue(schemeless.isEmpty,
                      "these would ship an Open button that opens nothing: \(schemeless)")
    }

    /// Catches the one mistake that matters: promoting an app to the catalog
    /// without removing its wishlist line, or the reverse.
    ///
    /// This used to parse the wishlist back out of `SchemeRegistry.swift` as
    /// text, because the wishlist was a comment. 0065 made it data, so the test
    /// reads the array — the source-scraping and its "the parser has drifted"
    /// guard are gone, and with them the possibility of the test passing
    /// vacuously because a format changed.
    @MainActor
    func testNoAppIsBothShippedAndOnTheWishlist() {
        XCTAssertFalse(SchemeRegistry.wishlist.isEmpty)
        let shipped = Set(SchemeRegistry.known.map(\.name))
        for wish in SchemeRegistry.wishlist {
            XCTAssertFalse(shipped.contains(wish.name),
                           "\(wish.name) is both shipped and listed as wanted")
        }
    }

    /// A wishlist entry exists to record a guess that failed, so the guess has
    /// to be there.
    @MainActor
    func testEveryWishRecordsTheSchemeThatWasTried() {
        for wish in SchemeRegistry.wishlist {
            XCTAssertFalse(wish.tried.isEmpty, "\(wish.name) records no attempted scheme")
        }
    }

    /// Wishlist names must be unique, or the request sheet's answer depends on
    /// array order.
    @MainActor
    func testWishlistNamesAreUnique() {
        let names = SchemeRegistry.wishlist.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
    }

    // MARK: Aliases (0065)

    /// The bug aliases were added for: before them, searching the most likely
    /// query a new user types returned nothing at all.
    @MainActor
    func testSearchingTwitterFindsX() {
        let hits = AppSearch.sections(SchemeRegistry.known, name: \.name,
                                      terms: { [$0.name] + $0.aliases },
                                      query: "Twitter")
        XCTAssertEqual(hits.first?.rows.first?.name, "X")
    }

    /// An alias hit ranks like a name hit, or X lands under everything that
    /// merely contains those letters.
    @MainActor
    func testAliasPrefixRanksLikeANamePrefix() {
        let hits = AppSearch.sections(SchemeRegistry.known, name: \.name,
                                      terms: { [$0.name] + $0.aliases },
                                      query: "twit")
        XCTAssertEqual(hits.first?.rows.first?.name, "X")
    }

    /// The split that keeps the letter rail honest: aliases reach searching and
    /// never reach browsing, so X stays under X and never appears under T.
    @MainActor
    func testAliasesDoNotAffectBrowsingOrder() {
        let browse = AppSearch.sections(SchemeRegistry.known, name: \.name,
                                        terms: { [$0.name] + $0.aliases },
                                        query: "")
        let sectionOf = { (app: String) -> String? in
            browse.first { $0.rows.contains { $0.name == app } }?.title
        }
        XCTAssertEqual(sectionOf("X"), "X")
        XCTAssertNil(browse.first { $0.title == "T" }?.rows.first { $0.name == "X" })
    }

    /// The row shows which alias answered, so "I searched Twitter and got X"
    /// reads as understanding rather than a mistake.
    @MainActor
    func testMatchedAliasIsReportedOnlyWhenTheNameDidNotMatch() {
        XCTAssertEqual(AppSearch.matchedAlias(name: "X", aliases: ["Twitter"], query: "twit"),
                       "Twitter")
        XCTAssertNil(AppSearch.matchedAlias(name: "X", aliases: ["Twitter"], query: "x"))
        XCTAssertNil(AppSearch.matchedAlias(name: "X", aliases: ["Twitter"], query: ""))
    }

    /// An alias that is *another* app's name would send a request for that app
    /// to the wrong answer, and put the wrong row under the search.
    ///
    /// Scoped to other entries on purpose. An alias that normalises to its own
    /// entry's name is fine and often useful, because `AppNameMatch` strips
    /// punctuation and spaces while `AppSearch` does not: "Whats App" collapses
    /// to WhatsApp here, and is still the only reason searching with the space
    /// finds anything.
    @MainActor
    func testNoAliasIsAnotherAppsName() {
        for entry in SchemeRegistry.known {
            let others = Set(SchemeRegistry.known
                .filter { $0.name != entry.name }
                .map { AppNameMatch.normalize($0.name) })
            for alias in entry.aliases {
                XCTAssertFalse(others.contains(AppNameMatch.normalize(alias)),
                               "\(entry.name)'s alias \"\(alias)\" is another app's name")
            }
        }
    }

    /// The same rule across the two lists: a wishlist alias must not name a
    /// shipped app, or a request for the shipped one would be told to wait.
    @MainActor
    func testNoWishlistAliasIsAShippedAppsName() {
        let shipped = Set(SchemeRegistry.known.map { AppNameMatch.normalize($0.name) })
        for wish in SchemeRegistry.wishlist {
            for alias in wish.aliases {
                XCTAssertFalse(shipped.contains(AppNameMatch.normalize(alias)),
                               "wishlist \(wish.name)'s alias \"\(alias)\" is a shipped app")
            }
        }
    }
}
