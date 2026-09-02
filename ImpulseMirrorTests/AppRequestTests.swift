import XCTest
@testable import ImpulseMirror

/// The app request path (0065): what may be sent, what is said back, and the
/// two things that must never happen — a duplicate vote, and a latched name for
/// a request that did not land.
final class AppRequestTests: XCTestCase {

    private func freshDefaults(_ name: String = #function) -> UserDefaults {
        let suite = "AppRequestTests.\(name)"
        UserDefaults().removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite)!
    }

    // MARK: normalize

    func testNormalizeAcceptsRealAppNames() {
        for name in ["Disney+", "Chess.com", "H&M", "Yahoo! Finance", "Words with Friends", "X"] {
            XCTAssertEqual(AppRequest.normalize(name), name, name)
        }
    }

    func testNormalizeTrimsSurroundingWhitespace() {
        XCTAssertEqual(AppRequest.normalize("  Duolingo \n"), "Duolingo")
    }

    func testNormalizeRejectsEmptyAndOverlongNames() {
        XCTAssertNil(AppRequest.normalize(""))
        XCTAssertNil(AppRequest.normalize("   "))
        XCTAssertNil(AppRequest.normalize(String(repeating: "a", count: 65)))
        XCTAssertNotNil(AppRequest.normalize(String(repeating: "a", count: 64)))
    }

    /// The charset is the thing standing between an unauthenticated text column
    /// and arbitrary content, so it is worth pinning by example.
    func testNormalizeRejectsAnythingThatIsNotAnAppName() {
        XCTAssertNil(AppRequest.normalize("someone@example.com"))     // an email
        XCTAssertNil(AppRequest.normalize("two\nlines"))              // a newline
        XCTAssertNil(AppRequest.normalize("https://example.com"))     // a URL
        XCTAssertNil(AppRequest.normalize("<script>"))                // markup
    }

    // MARK: the answer, which depends on the app and not on the request

    func testKnownAppIsRecognisedByItsOwnName() {
        guard case .inCatalog(let name)? = AppRequest.answer(for: "instagram") as AppRequest.Outcome? else {
            return XCTFail("Instagram should be recognised")
        }
        XCTAssertEqual(name, "Instagram")
    }

    /// The whole reason aliases exist: X is named X, and people type Twitter.
    func testKnownAppIsRecognisedByAlias() {
        guard case .inCatalog(let name) = AppRequest.answer(for: "Twitter") else {
            return XCTFail("Twitter should resolve to X")
        }
        XCTAssertEqual(name, "X")
    }

    func testWishlistAppIsRecognised() {
        guard case .onWishlist(let name) = AppRequest.answer(for: "Fastmail") else {
            return XCTFail("Fastmail is on the wishlist")
        }
        XCTAssertEqual(name, "Fastmail")
    }

    func testWishlistAliasIsRecognised() {
        guard case .onWishlist(let name) = AppRequest.answer(for: "HBO Max") else {
            return XCTFail("HBO Max should resolve to the wishlist's Max")
        }
        XCTAssertEqual(name, "Max")
    }

    func testUnknownAppFallsThroughToReceived() {
        XCTAssertEqual(AppRequest.answer(for: "Some App Nobody Has"), .received)
    }

    // MARK: resolve and the mail draft

    /// An app we already ship is answered in-app and never becomes an email.
    /// A request for something already in the catalog is noise in the inbox.
    @MainActor
    func testACatalogHitProducesNoMailDraft() {
        let resolved = AppRequest.resolve("Twitter")
        XCTAssertEqual(resolved?.outcome, .inCatalog(name: "X"))
        XCTAssertNil(resolved?.mail)
    }

    @MainActor
    func testAWishlistHitStillOffersADraft() {
        // Saying "we already know" must not swallow the request: a wishlist
        // vote is the most useful thing this feature collects.
        let resolved = AppRequest.resolve("Fastmail")
        XCTAssertEqual(resolved?.outcome, .onWishlist(name: "Fastmail"))
        XCTAssertNotNil(resolved?.mail)
    }

    @MainActor
    func testAnUnknownAppProducesADraft() {
        let resolved = AppRequest.resolve("Some App Nobody Has")
        XCTAssertEqual(resolved?.outcome, .received)
        XCTAssertNotNil(resolved?.mail)
    }

    @MainActor
    func testAnUnsendableNameResolvesToNothing() {
        XCTAssertNil(AppRequest.resolve("  "))
        XCTAssertNil(AppRequest.resolve("someone@example.com"))
    }

    /// The draft goes to the same support address as Report a problem, carries
    /// the app name where an inbox can sort on it, and says which build asked.
    @MainActor
    func testTheDraftIsAddressedAndSubjectedForTriage() throws {
        let url = try XCTUnwrap(AppRequest.mailURL(for: "Duolingo"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, BugReport.supportAddress)
        let subject = parts.queryItems?.first { $0.name == "subject" }?.value
        XCTAssertEqual(subject, "App request: Duolingo")
        let body = try XCTUnwrap(parts.queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains("Duolingo"))
        XCTAssertTrue(body.contains(AppRequest.platform))
    }

    /// The prefilled text is the whole payload and the user reads it before
    /// sending, so it must carry nothing they would not want to send.
    @MainActor
    func testTheDraftCarriesNoIdentifier() throws {
        let url = try XCTUnwrap(AppRequest.mailURL(for: "Duolingo"))
        let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value)
        for forbidden in ["@", "uuid", "token", "id="] {
            XCTAssertFalse(body.lowercased().contains(forbidden),
                           "the draft body must not carry \(forbidden)")
        }
    }

    // MARK: the latch

    /// Latching happens when the composer opens, not when a request lands —
    /// with a mail hand-off we cannot know the user pressed send. Optimistic on
    /// purpose: the cost is telling somebody their app arrived when they never
    /// asked, which is harmless; the alternative is never telling a real
    /// requester at all.
    @MainActor
    func testOpeningTheComposerLatchesTheName() {
        let defaults = freshDefaults()
        XCTAssertFalse(AppRequest.alreadySent("Fastmail", defaults))
        AppRequest.didOpenComposer(for: "Fastmail", defaults: defaults)
        XCTAssertTrue(AppRequest.alreadySent("Fastmail", defaults))
    }

    /// Matching is case- and punctuation-insensitive, so a second spelling of
    /// the same app does not produce a second thing to watch for.
    @MainActor
    func testTheLatchIsCaseAndPunctuationInsensitive() {
        let defaults = freshDefaults()
        AppRequest.didOpenComposer(for: "Disney+", defaults: defaults)
        XCTAssertTrue(AppRequest.alreadySent("disney +", defaults))
    }

    @MainActor
    func testAnUnsendableNameIsNeverLatched() {
        let defaults = freshDefaults()
        AppRequest.didOpenComposer(for: "   ", defaults: defaults)
        XCTAssertTrue(AppRequest.sentNames(defaults).isEmpty)
    }

    // MARK: the arrival notice

    /// The promise in the confirmation: "we will let you know on the home
    /// screen when this app is available".
    func testArrivalNoticesARequestedAppThatLaterShips() {
        let defaults = freshDefaults()
        defaults.set(["Fastmail"], forKey: AppRequest.sentKey)

        XCTAssertNil(AppArrival.next(defaults: defaults),
                     "Fastmail is on the wishlist, not in the catalog")

        // Now pretend a later build shipped it.
        let shipped = SchemeRegistry.Entry(name: "Fastmail", scheme: "fastmail://",
                                           verifiedOn: "2026-09-01", symbol: "envelope",
                                           category: .mail)
        let arrival = AppArrival.next(defaults: defaults, catalog: [shipped])
        XCTAssertEqual(arrival?.entry.name, "Fastmail")
    }

    func testAcknowledgingAnArrivalStopsItReappearing() {
        let defaults = freshDefaults()
        defaults.set(["Fastmail"], forKey: AppRequest.sentKey)
        let shipped = SchemeRegistry.Entry(name: "Fastmail", scheme: "fastmail://",
                                           verifiedOn: "2026-09-01", symbol: "envelope",
                                           category: .mail)
        AppArrival.acknowledge("Fastmail", defaults: defaults)
        XCTAssertNil(AppArrival.next(defaults: defaults, catalog: [shipped]))
    }

    /// A requested name that never ships stays latched, so the user is not told
    /// their app arrived when it did not.
    func testUnshippedRequestProducesNoNotice() {
        let defaults = freshDefaults()
        defaults.set(["Some App Nobody Has"], forKey: AppRequest.sentKey)
        XCTAssertNil(AppArrival.next(defaults: defaults))
    }
}

/// The matcher all three callers share (0065).
final class AppNameMatchTests: XCTestCase {
    func testNormalizeFoldsCaseAndStripsPunctuation() {
        XCTAssertEqual(AppNameMatch.normalize("Disney+"), AppNameMatch.normalize("disney +"))
        XCTAssertEqual(AppNameMatch.normalize("Chess.com"), AppNameMatch.normalize("chesscom"))
        XCTAssertNil(AppNameMatch.normalize("  "))
        XCTAssertNil(AppNameMatch.normalize("+++"))
    }

    /// Deliberately equality, not substring: "insta" must NOT claim to be
    /// Instagram here, or the sheet would tell somebody their request was
    /// already handled when it was not. Partial matching belongs in AppSearch.
    func testMatchingIsExactRatherThanFuzzy() {
        XCTAssertTrue(AppNameMatch.names("instagram", name: "Instagram", aliases: []))
        XCTAssertFalse(AppNameMatch.names("insta gram x", name: "Instagram", aliases: []))
        XCTAssertTrue(AppNameMatch.names("insta", name: "Instagram", aliases: ["Insta"]))
    }
}
