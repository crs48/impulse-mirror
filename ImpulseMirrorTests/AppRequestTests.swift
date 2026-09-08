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

    /// A "+" is legal in a URL query, so URLComponents leaves it alone and a
    /// client that form-decodes the mailto turns it into a space. The raw URL
    /// has to carry %2B, and this asserts on the raw string because reading the
    /// value back through URLComponents decodes it and hides the difference.
    @MainActor
    func testAPlusInTheNameSurvivesAsPercentEncoding() throws {
        let url = try XCTUnwrap(AppRequest.mailURL(for: "Disney+"))
        XCTAssertTrue(url.absoluteString.contains("Disney%2B"),
                      "a plus must be encoded, not left literal: \(url.absoluteString)")
        XCTAssertFalse(url.absoluteString.contains("Disney+"),
                       "a literal plus reads as a space in some mail clients")
    }

    /// An ampersand would otherwise end the query value early.
    @MainActor
    func testAnAmpersandInTheNameIsEncoded() throws {
        let url = try XCTUnwrap(AppRequest.mailURL(for: "H&M"))
        XCTAssertTrue(url.absoluteString.contains("H%26M"), url.absoluteString)
    }

    @MainActor
    func testAnUnusableNameComposesNothing() {
        XCTAssertNil(AppRequest.mailURL(for: "   "))
        XCTAssertNil(AppRequest.mailURL(for: String(repeating: "a", count: 65)))
    }
}
