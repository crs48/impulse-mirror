import XCTest
@testable import ImpulseMirror

/// The desk contract, asserted from the **app's** side (0056).
///
/// Both halves of this protocol were tested before and the protocol itself was
/// not: the server's suite asserts its own status codes, and the app asserted
/// nothing at all. The 404 / 429 / 403 / 503 semantics lived in two comment
/// blocks that agreed with each other by hand and had no mechanism to keep
/// agreeing.
///
/// The seam is `obtainPilot(session:)`, which has always taken an injectable
/// `URLSession` and never had a caller that used it.
final class DeskContractTests: XCTestCase {

    override func setUp() {
        super.setUp()
        ProvisionedKey.clear()
    }

    override func tearDown() {
        ProvisionedKey.clear()
        StubProtocol.reset()
        super.tearDown()
    }

    // MARK: - The happy path

    func testAGrantIsCachedWithItsModelsAndExpiry() async throws {
        let expiry = Date().addingTimeInterval(10 * 86_400)
        StubProtocol.respond(status: 200, body: grantJSON(expiresAt: expiry))

        let grant = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())

        XCTAssertEqual(grant.key, "sk-or-v1-test")
        XCTAssertEqual(ProvisionedKey.current(), "sk-or-v1-test")
        XCTAssertEqual(ProvisionedKey.currentModel(), "primary/model")
        XCTAssertEqual(ProvisionedKey.currentModels(), ["primary/model", "backup/model"])
        XCTAssertEqual(ProvisionedKey.currentExpiry()?.timeIntervalSince1970 ?? 0,
                       expiry.timeIntervalSince1970, accuracy: 1)
    }

    /// A desk that predates 0056 sends neither field. The app must keep working
    /// — a rollback of the desk must not brick every install mid-week — and must
    /// assume a *short* life, so it renews early rather than holding a corpse.
    func testAPre0056GrantStillWorksAndAssumesAWeek() async throws {
        StubProtocol.respond(status: 200,
                             body: #"{"key":"sk-old","model":"only/model"}"#)

        _ = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())

        XCTAssertEqual(ProvisionedKey.currentModels(), ["only/model"])
        let expiry = try XCTUnwrap(ProvisionedKey.currentExpiry())
        XCTAssertEqual(expiry.timeIntervalSinceNow, 7 * 86_400, accuracy: 60)
    }

    // MARK: - The refusals

    /// `PILOT_MODE` off. Not an upstream error: from the caller's point of view
    /// it is the same situation as "not entitled" — no key is coming.
    func testPilotModeOffReadsAsMissingKey() async {
        StubProtocol.respond(status: 404, body: #"{"error":"not_found"}"#)
        await assertThrowsMissingKey()
    }

    /// The weekly rule, with a usable key in hand: not a failure at all. Asking
    /// again is what produced the 429, and the answer is the key we have.
    func testTheWeeklyRuleWithAValidCachedKeyReturnsTheCachedGrant() async throws {
        ProvisionedKey.store(.init(key: "sk-current", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(3 * 86_400)))
        StubProtocol.respond(status: 429, body: #"{"error":"already_issued_this_week"}"#)

        let grant = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())

        XCTAssertEqual(grant.key, "sk-current")
    }

    /// The trap 0056 names: a 429 with nothing usable cached. Before, this fell
    /// through to `.upstream(429)` and the Diagnostics copy called the weekly
    /// rule a transport failure. It is neither — it is "no key is coming this
    /// week".
    func testTheWeeklyRuleWithoutAValidCachedKeyReadsAsMissingKey() async {
        StubProtocol.respond(status: 429, body: #"{"error":"already_issued_this_week"}"#)
        await assertThrowsMissingKey()
    }

    /// An **expired** cached key is not a cached key. This is the same trap
    /// wearing a different hat: the Keychain still holds something, and treating
    /// its presence as sufficient is what let a dead credential live forever.
    func testAnExpiredCachedKeyDoesNotSatisfyA429() async {
        ProvisionedKey.store(.init(key: "sk-dead", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(-3600)))
        StubProtocol.respond(status: 429, body: #"{"error":"already_issued_this_week"}"#)
        await assertThrowsMissingKey()
    }

    func testAWrongTokenIsAnUpstreamError() async {
        StubProtocol.respond(status: 403, body: #"{"error":"forbidden"}"#)
        do {
            _ = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())
            XCTFail("expected a throw")
        } catch ReviewError.upstream(let status, _) {
            XCTAssertEqual(status, 403)
        } catch {
            XCTFail("got \(error)")
        }
    }

    func testAnUpstreamProvisioningFailureSurfacesItsStatus() async {
        StubProtocol.respond(status: 503, body: #"{"error":"upstream_unavailable"}"#)
        do {
            _ = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())
            XCTFail("expected a throw")
        } catch ReviewError.upstream(let status, _) {
            XCTAssertEqual(status, 503)
        } catch {
            XCTFail("got \(error)")
        }
    }

    /// A 200 we cannot read must leave the cache exactly as it was. A
    /// half-applied grant — key stored, model missing — is worse than no grant,
    /// because the resolver would hold a key it cannot use and never ask again.
    func testAMalformedGrantDoesNotPoisonTheCache() async {
        StubProtocol.respond(status: 200, body: #"{"kee":"oops"}"#)
        _ = try? await ProvisionedKey.obtainPilot(session: StubProtocol.session())
        XCTAssertNil(ProvisionedKey.current())
        XCTAssertNil(ProvisionedKey.currentModel())
        XCTAssertTrue(ProvisionedKey.currentModels().isEmpty)
    }

    // MARK: - What actually goes on the wire

    func testTheRequestCarriesThePilotIdAndTheTokenHeader() async throws {
        StubProtocol.respond(status: 200, body: grantJSON())
        _ = try await ProvisionedKey.obtainPilot(id: "canary-1", token: "s3cret",
                                                 session: StubProtocol.session())

        let request = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/pilot-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-pilot-token"), "s3cret")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        XCTAssertEqual(String(data: body, encoding: .utf8), #"{"pilotId":"canary-1"}"#)
    }

    /// An empty token sends no header at all — which is what the deployed desk
    /// expects, and what keeps `PILOT_TOKEN` optional rather than required.
    func testAnEmptyTokenSendsNoHeader() async throws {
        StubProtocol.respond(status: 200, body: grantJSON())
        _ = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())
        XCTAssertNil(StubProtocol.lastRequest?.value(forHTTPHeaderField: "x-pilot-token"))
    }

    // MARK: - The paid route (0061)

    /// `/v1/key` was written in 0044 and, until 0061, had no caller anywhere in
    /// the app. Its status codes were therefore asserted by nobody: the server
    /// suite tested `issueKey`'s return values and this suite tested the pilot
    /// route's HTTP. These fill the gap — same three refusals, same grant shape,
    /// against the function a subscriber actually calls.

    func testAnEntitledGrantIsCachedWithItsModelsAndExpiry() async throws {
        let expiry = Date().addingTimeInterval(10 * 86_400)
        StubProtocol.respond(status: 200, body: grantJSON(expiresAt: expiry))

        let grant = try await ProvisionedKey.obtainEntitled(jws: "eyJ-test",
                                                            session: StubProtocol.session())

        XCTAssertEqual(grant.key, "sk-or-v1-test")
        XCTAssertEqual(ProvisionedKey.currentModels(), ["primary/model", "backup/model"])
        XCTAssertEqual(ProvisionedKey.currentExpiry()?.timeIntervalSince1970 ?? 0,
                       expiry.timeIntervalSince1970, accuracy: 1)
    }

    func testTheEntitledRequestPostsTheJWSToTheKeyRoute() async throws {
        StubProtocol.respond(status: 200, body: grantJSON())
        _ = try await ProvisionedKey.obtainEntitled(jws: "eyJ-proof",
                                                    session: StubProtocol.session())

        let request = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/key")
        // No pilot token on this route, ever: the proof IS the credential.
        XCTAssertNil(request.value(forHTTPHeaderField: "x-pilot-token"))
        let body = try XCTUnwrap(StubProtocol.lastBody)
        XCTAssertEqual(String(data: body, encoding: .utf8), #"{"jws":"eyJ-proof"}"#)
    }

    /// 403 — nobody has paid, or the subscription lapsed. `.missingKey` rather
    /// than an upstream error because it is a situation, not a breakage: no key
    /// is coming until somebody subscribes.
    func testNotEntitledReadsAsMissingKey() async {
        StubProtocol.respond(status: 403, body: #"{"error":"not_entitled"}"#)
        do {
            _ = try await ProvisionedKey.obtainEntitled(jws: "eyJ-lapsed",
                                                        session: StubProtocol.session())
            XCTFail("expected a throw")
        } catch ReviewError.missingKey {
            // the assertion
        } catch {
            XCTFail("got \(error) — a refusal was mistaken for a transport failure")
        }
    }

    /// 0061 brought the pilot's weekly rule to the paid route, so the paid route
    /// inherits its 429 semantics too: with a usable key in hand this is not a
    /// failure, it is the answer.
    func testThePaidWeeklyRuleWithAValidCachedKeyReturnsTheCachedGrant() async throws {
        ProvisionedKey.store(.init(key: "sk-current", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(3 * 86_400)))
        StubProtocol.respond(status: 429, body: #"{"error":"already_issued_this_week"}"#)

        let grant = try await ProvisionedKey.obtainEntitled(jws: "eyJ-test",
                                                            session: StubProtocol.session())

        XCTAssertEqual(grant.key, "sk-current")
    }

    /// A dead key must not be kept when the replacement attempt fails. This is
    /// the `clearFirst` branch: there is nothing to lose, and a corpse the
    /// Keychain reports as healthy is the longest-lived bug this pipeline has
    /// had (0056).
    func testAFailedReplacementOfADeadKeyLeavesNothingCached() async {
        ProvisionedKey.store(.init(key: "sk-dead", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(-3600)))
        StubProtocol.respond(status: 503, body: #"{"error":"upstream_unavailable"}"#)

        _ = try? await ProvisionedKey.obtainEntitled(jws: "eyJ-test",
                                                     session: StubProtocol.session())

        XCTAssertNil(ProvisionedKey.current())
    }

    /// ...and the mirror image, which is what the desk's three-day overlap is
    /// for: a renewal that fails while the current key is still valid must not
    /// cost the review that key can still write.
    func testAFailedRenewalOfAValidKeyKeepsIt() async {
        ProvisionedKey.store(.init(key: "sk-alive", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(2 * 86_400)))
        StubProtocol.respond(status: 503, body: #"{"error":"upstream_unavailable"}"#)

        _ = try? await ProvisionedKey.obtainEntitled(jws: "eyJ-test",
                                                     session: StubProtocol.session())

        XCTAssertEqual(ProvisionedKey.current(), "sk-alive")
    }

    // MARK: - Helpers

    private func assertThrowsMissingKey(file: StaticString = #filePath,
                                        line: UInt = #line) async {
        do {
            _ = try await ProvisionedKey.obtainPilot(session: StubProtocol.session())
            XCTFail("expected a throw", file: file, line: line)
        } catch ReviewError.missingKey {
            // the assertion
        } catch {
            XCTFail("got \(error) — a refusal was mistaken for a transport failure",
                    file: file, line: line)
        }
    }

    private func grantJSON(expiresAt: Date = Date().addingTimeInterval(10 * 86_400)) -> String {
        let iso = ISO8601DateFormatter().string(from: expiresAt)
        return """
        {"key":"sk-or-v1-test","model":"primary/model",
         "models":["primary/model","backup/model"],"expiresAt":"\(iso)"}
        """
    }
}

// MARK: - The stub

/// A `URLProtocol` that answers every request from a canned response and records
/// what it was asked (0056).
///
/// The repo had no network-stubbing seam at all, which is why `obtainPilot`'s
/// `session:` parameter sat unused since 0053.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var body = ""
    /// Per-path overrides (0083 WP5, additive): a wake makes several desk
    /// calls in one run, and asserting the study call needs the pilot mint and
    /// the receipt flush answered differently. Paths not routed fall back to
    /// the plain canned response, so every pre-WP5 test reads exactly as it
    /// did.
    nonisolated(unsafe) private static var routes: [String: (status: Int, body: String)] = [:]
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: Data?
    /// Every request this stub answered, in order — (path, body). The wake
    /// tests read specific calls out of a multi-call run instead of racing
    /// `lastRequest`.
    nonisolated(unsafe) static var requestLog: [(path: String, body: Data?)] = []
    /// Counts requests, for proving a guard suppresses them rather than merely
    /// serialising them.
    nonisolated(unsafe) static var countRequests = false
    nonisolated(unsafe) static var requestCount = 0

    static func respond(status: Int, body: String) {
        Self.status = status
        Self.body = body
        lastRequest = nil
        lastBody = nil
        requestCount = 0
        requestLog = []
    }

    /// Route one path to its own response, leaving the default for the rest.
    static func respond(path: String, status: Int, body: String) {
        routes[path] = (status, body)
    }

    static func reset() {
        status = 200
        body = ""
        routes = [:]
        lastRequest = nil
        lastBody = nil
        countRequests = false
        requestCount = 0
        requestLog = []
    }

    /// The recorded bodies sent to one path, in order.
    static func bodies(for path: String) -> [Data] {
        requestLog.filter { $0.path == path }.compactMap(\.body)
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        if Self.countRequests { Self.requestCount += 1 }
        // `URLProtocol` strips the body into a stream, so read it back out —
        // otherwise "what did we actually send" is untestable.
        Self.lastBody = request.httpBody ?? request.httpBodyStream.map { stream in
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(contentsOf: buffer[0..<read])
            }
            return data
        }
        let path = request.url?.path ?? ""
        Self.requestLog.append((path: path, body: Self.lastBody))

        let answer = Self.routes[path] ?? (Self.status, Self.body)
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.0,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
