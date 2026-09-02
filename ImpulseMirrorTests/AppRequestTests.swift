import XCTest
@testable import ImpulseMirror

/// Requesting an app (0065). The whole feature is a prefilled email, so the
/// tests are about what that draft contains and what never reaches it.
final class AppRequestTests: XCTestCase {

    func testNormalizeTrimsAndBounds() {
        XCTAssertEqual(AppRequest.normalize("  Duolingo \n"), "Duolingo")
        XCTAssertNil(AppRequest.normalize(""))
        XCTAssertNil(AppRequest.normalize("   "))
        XCTAssertNil(AppRequest.normalize(String(repeating: "a", count: 65)))
        XCTAssertNotNil(AppRequest.normalize(String(repeating: "a", count: 64)))
    }

    /// App names contain punctuation, and the draft is editable anyway — so
    /// this deliberately does NOT screen characters. The earlier design needed
    /// a charset because the name landed in a database column; a mail subject
    /// has no such requirement, and refusing "Chess.com" would be a rule
    /// serving nothing.
    func testRealAppNamesSurviveIntact() {
        for name in ["Disney+", "Chess.com", "H&M", "Yahoo! Finance", "X"] {
            XCTAssertEqual(AppRequest.normalize(name), name, name)
        }
    }

    /// The draft goes to the same support address as Report a problem and
    /// carries the app name where an inbox can sort on it.
    @MainActor
    func testTheDraftIsAddressedAndSubjectedForTriage() throws {
        let url = try XCTUnwrap(AppRequest.mailURL(for: "Duolingo"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, BugReport.supportAddress)
        XCTAssertEqual(parts.queryItems?.first { $0.name == "subject" }?.value,
                       "App request: Duolingo")
        let body = try XCTUnwrap(parts.queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains("Duolingo"))
        XCTAssertTrue(body.contains(AppRequest.platform))
    }

    /// The prefilled text is the entire payload and the user reads it before
    /// sending, so it must carry nothing they would not want to send.
    @MainActor
    func testTheDraftCarriesNoIdentifier() throws {
        let url = try XCTUnwrap(AppRequest.mailURL(for: "Duolingo"))
        let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value)
        for forbidden in ["uuid", "token", "id=", "device"] {
            XCTAssertFalse(body.lowercased().contains(forbidden),
                           "the draft body must not carry \(forbidden)")
        }
    }

    @MainActor
    func testAnUnusableNameComposesNothing() {
        XCTAssertNil(AppRequest.mailURL(for: "   "))
        XCTAssertNil(AppRequest.mailURL(for: String(repeating: "a", count: 65)))
    }
}
