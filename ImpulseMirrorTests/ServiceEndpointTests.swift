import XCTest
@testable import ImpulseMirror

final class ServiceEndpointTests: XCTestCase {
    func testMissingOrInvalidConfigurationNeverSelectsAnUpstreamService() {
        for raw in [nil, "", "  \n", "$(DESK_BASE_URL)", "example.com", "https:",
                    "file:///tmp/service", "https://user:secret@example.com",
                    "https://example.com/api", "https://example.com?token=secret",
                    "https://example.com#fragment"] as [String?] {
            XCTAssertNil(ServiceEndpoint.url(raw), "unexpected endpoint: \(raw ?? "nil")")
        }
    }

    func testExplicitHTTPSOriginIsAccepted() {
        XCTAssertEqual(ServiceEndpoint.url(" https://desk.example.com:8443/ \n")?.absoluteString,
                       "https://desk.example.com:8443/")
    }

    func testPlainHTTPIsOnlyAllowedForExplicitLocalDevelopment() {
        for host in ["localhost", "127.0.0.1", "[::1]"] {
            let raw = "http://\(host):3000"
            XCTAssertNil(ServiceEndpoint.url(raw))
            XCTAssertNotNil(ServiceEndpoint.url(raw, allowLoopbackHTTP: true))
        }
        for host in ["example.com", "localhost.example.com", "192.168.1.1"] {
            XCTAssertNil(ServiceEndpoint.url("http://\(host)", allowLoopbackHTTP: true))
        }
    }

    @MainActor
    func testMissingDeskMakesNoProvisioningOrReceiptRequest() async {
        StubProtocol.reset()
        let session = StubProtocol.session()
        defer { session.invalidateAndCancel(); StubProtocol.reset() }
        do {
            _ = try await ProvisionedKey.obtainPilot(session: session, baseURL: nil)
            XCTFail("an unconfigured desk must not provision")
        } catch {
            XCTAssertEqual(error as? ReviewError, .serviceNotConfigured)
        }
        let receipt = ReviewReceipt(week: "2026-W47", outcome: "produced", errorCode: nil)
        let result = await ReviewReceiptOutbox.send(receipt, pilotId: "synthetic",
                                                   session: session, baseURL: nil)
        XCTAssertEqual(result, .retryLater, "keep the receipt until a service is configured")
        XCTAssertNil(StubProtocol.lastRequest)
    }

    func testMissingCorpusMakesNoContributionRequest() async {
        StubProtocol.reset()
        let session = StubProtocol.session()
        defer { session.invalidateAndCancel(); StubProtocol.reset() }
        let payload = ResearchPayload(week: "2026-W47", appVersion: "0.1.0",
                                      platform: .iOS, cells: [])
        do {
            try await ResearchContribution.post(payload, baseURL: nil, session: session)
            XCTFail("an unconfigured corpus must not receive a contribution")
        } catch {
            XCTAssertEqual(error as? ReviewError, .serviceNotConfigured)
        }
        XCTAssertNil(StubProtocol.lastRequest)
    }
}
