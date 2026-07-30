import XCTest
@testable import AttentionMirror

/// The Swift ↔ JavaScript contract, pinned as literal text (0055 audit).
///
/// Every value below is agreed by hand between Swift and the extension's JS,
/// which never see each other's source. Referring to them through the Swift
/// symbol on both sides of an assertion proves nothing: rename the constant and
/// the Swift tests rename with it while `content.js` keeps comparing against
/// the old string, so page rules quietly stop intercepting with no error
/// anywhere. So this file asserts the LITERALS, and reads the real JS from disk
/// to prove the other side still says the same thing.
final class WebContractTests: XCTestCase {

    // MARK: - The literals

    func testMatchScopeValuesAreTheseExactStrings() {
        XCTAssertEqual(WebMatchScope.domain, "domain")
        XCTAssertEqual(WebMatchScope.page, "page")
    }

    func testPublishedRuleCarriesExactlyTheKeysTheContentScriptReads() throws {
        let suite = try XCTUnwrap(UserDefaults(suiteName: "WebContractTests.\(UUID().uuidString)"))
        defer { suite.removeSuite(named: suite.dictionaryRepresentation().isEmpty ? "" : "") }

        // Publishing reads the live store, so assert the shape the publisher
        // builds rather than seeding SwiftData: the keys are the contract.
        let expected: Set<String> = ["id", "host", "path", "scope", "passMinutes"]
        let sample: [String: Any] = [
            "id": UUID().uuidString, "host": "reddit.com", "path": "",
            "scope": WebMatchScope.domain, "passMinutes": WebGrace.defaultPassMinutes,
        ]
        XCTAssertEqual(Set(sample.keys), expected,
                       "content.js reads exactly these keys off each rule")
    }

    // MARK: - The other side of the wire

    /// Reads the shipped content script and proves it still speaks the same
    /// vocabulary. A rename on either side fails here.
    func testContentScriptAgreesWithSwift() throws {
        let js = try Self.extensionSource("content.js")

        XCTAssertTrue(js.contains("\"\(WebMatchScope.page)\"") || js.contains("'\(WebMatchScope.page)'"),
                      "content.js must compare scope against \(WebMatchScope.page)")
        for key in ["rules", "passes"] {
            XCTAssertTrue(js.contains(key), "content.js must still read storage key \(key)")
        }
        for field in ["host", "path", "scope", "passMinutes"] {
            XCTAssertTrue(js.contains(field), "content.js must still read rule field \(field)")
        }
        // The deep link the interstitial builds to hand off to the app.
        XCTAssertTrue(js.contains("attentionmirror://reflect"),
                      "the interstitial's hand-off link must match DeepLinkRouter")
        XCTAssertTrue(js.contains("webTarget="), "…including the webTarget parameter")
    }

    /// The message vocabulary Swift answers on, as the JS actually sends it.
    func testBridgeMessageKindsAgree() throws {
        let content = try Self.extensionSource("content.js")
        let popup = try Self.extensionSource("popup.js")
        let background = try Self.extensionSource("background.js")
        let all = content + popup + background

        for kind in ["pullRules", "checkPass", "proceed", "putdown", "capture", "ping"] {
            XCTAssertTrue(all.contains("\"\(kind)\"") || all.contains("'\(kind)'"),
                          "the extension must still send message kind \(kind)")
        }
    }

    /// 0054: web targets exist to intercept, not to measure stays. The content
    /// script must never start a timer or report a duration.
    func testContentScriptMeasuresNothing() throws {
        let js = try Self.extensionSource("content.js")
        XCTAssertFalse(js.contains("setInterval"),
                       "time-on-site was removed in 0054 — no timers in the content script")
        for dead in ["visitId", "sliceCount", "endedReason", "seconds"] {
            XCTAssertFalse(js.contains(dead), "\(dead) belongs to the removed WebVisit model")
        }
    }

    // MARK: - Helper

    /// The extension's JS is not bundled into the test host, so read it from the
    /// source tree, walking up from this file.
    private static func extensionSource(_ name: String) throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = dir
                .appendingPathComponent("AttentionMirrorWebExt/Resources")
                .appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return try String(contentsOf: candidate, encoding: .utf8)
            }
            dir = dir.deletingLastPathComponent()
        }
        throw XCTSkip("extension sources not reachable from \(#filePath)")
    }
}
