import XCTest
@testable import AttentionMirror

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

    // MARK: submit

    @MainActor
    func testSubmitSendsOnceAndLatchesTheName() async {
        let defaults = freshDefaults()
        var sent: [AppRequest.Body] = []
        let outcome = await AppRequest.submit("Fastmail", defaults: defaults) { sent.append($0) }

        XCTAssertEqual(outcome, .onWishlist(name: "Fastmail"))
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first?.name, "Fastmail")
        XCTAssertTrue(AppRequest.alreadySent("Fastmail", defaults))
    }

    /// The latch governs the SEND. It does not govern what we say — a repeat
    /// request for a wishlist app still gets the wishlist answer, which is the
    /// 0065 split between "what we know about the app" and "whether we send".
    @MainActor
    func testDuplicateSendsNothingButAnswersTheSame() async {
        let defaults = freshDefaults()
        var sent: [AppRequest.Body] = []
        let first = await AppRequest.submit("Fastmail", defaults: defaults) { sent.append($0) }
        let second = await AppRequest.submit("Fastmail", defaults: defaults) { sent.append($0) }

        XCTAssertEqual(sent.count, 1, "the second request must not reach the desk")
        XCTAssertEqual(first, second, "and must still get the same answer")
    }

    /// Matching is case- and punctuation-insensitive, so "fast mail" cannot
    /// sneak a second vote past the latch.
    @MainActor
    func testDuplicateIsCaseAndPunctuationInsensitive() async {
        let defaults = freshDefaults()
        var sent: [AppRequest.Body] = []
        await AppRequest.submit("Disney+", defaults: defaults) { sent.append($0) }
        await AppRequest.submit("disney +", defaults: defaults) { sent.append($0) }
        XCTAssertEqual(sent.count, 1)
    }

    @MainActor
    func testFailedSendDoesNotLatchSoItCanBeRetried() async {
        struct Boom: Error {}
        let defaults = freshDefaults()
        let outcome = await AppRequest.submit("Fastmail", defaults: defaults) { _ in throw Boom() }

        XCTAssertEqual(outcome, .failed)
        XCTAssertFalse(AppRequest.alreadySent("Fastmail", defaults),
                       "a request that did not land must be retryable")
    }

    @MainActor
    func testUnsendableNameReturnsNilAndSendsNothing() async {
        let defaults = freshDefaults()
        var sent: [AppRequest.Body] = []
        let outcome = await AppRequest.submit("  ", defaults: defaults) { sent.append($0) }
        XCTAssertNil(outcome)
        XCTAssertTrue(sent.isEmpty)
    }

    @MainActor
    func testBodyCarriesNoIdentifier() async throws {
        let defaults = freshDefaults()
        var sent: [AppRequest.Body] = []
        await AppRequest.submit("Fastmail", defaults: defaults) { sent.append($0) }

        let json = try XCTUnwrap(String(data: JSONEncoder().encode(sent.first), encoding: .utf8))
        // Whatever else changes, the body stays four fields wide. An email, a
        // device id or an install uuid appearing here is the failure this test
        // exists to catch.
        let body = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["schema", "name", "platform", "appVersion"])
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
