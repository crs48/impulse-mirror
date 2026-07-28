import XCTest
import SwiftData
@testable import AttentionMirror

/// The web-tracking plumbing (0033, slimmed 0054): grace windows, capture
/// ingestion and dedupe — everything that doesn't need Safari or a device.
@MainActor
final class WebTrackingTests: XCTestCase {

    /// A throwaway in-memory store so tests never touch the app's real database.
    private func makeContext() -> ModelContext {
        let schema = Schema([WebTarget.self, Reach.self, Target.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// A throwaway defaults suite per test — the shared App Group isn't
    /// available (or wanted) in the test runner.
    private func makeSuite() -> UserDefaults {
        let name = "test.web.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        suite.removePersistentDomain(forName: name)
        return suite
    }

    // MARK: WebGrace — pass + bounce windows

    func testFreshRuleShouldReflect() {
        let suite = makeSuite()
        XCTAssertTrue(WebGrace.shouldReflect(UUID(), suite: suite))
    }

    func testPassSuppressesReflectionUntilExpiry() {
        let suite = makeSuite()
        let id = UUID()
        WebGrace.grantPass(id, minutes: 10, suite: suite)
        XCTAssertFalse(WebGrace.shouldReflect(id, suite: suite), "active pass → no prompt")
        XCTAssertTrue(WebGrace.shouldReflect(id, now: Date().addingTimeInterval(11 * 60), suite: suite),
                      "expired pass → prompt again")
    }

    func testBounceSuppressesBrieflyWithoutFullPass() {
        let suite = makeSuite()
        let id = UUID()
        WebGrace.stampBounce(id, suite: suite)
        XCTAssertFalse(WebGrace.shouldReflect(id, suite: suite), "within bounce → no prompt")
        XCTAssertTrue(WebGrace.shouldReflect(id, now: Date().addingTimeInterval(90), suite: suite),
                      "bounce is short — 90s later the prompt is back")
    }

    func testPassesAreScopedPerRule() {
        let suite = makeSuite()
        let passed = UUID(), other = UUID()
        WebGrace.grantPass(passed, suite: suite)
        XCTAssertFalse(WebGrace.shouldReflect(passed, suite: suite))
        XCTAssertTrue(WebGrace.shouldReflect(other, suite: suite), "a pass never leaks to other rules")
    }

    func testActivePassesDropsExpired() {
        let suite = makeSuite()
        let live = UUID(), dead = UUID()
        WebGrace.grantPass(dead, minutes: 10, suite: suite)
        // Simulate expiry by asking from the future via shouldReflect, and check
        // the published shape only carries the live pass.
        WebGrace.grantPass(live, minutes: 10, suite: suite)
        let active = WebGrace.activePasses(now: Date(), suite: suite)
        XCTAssertNotNil(active[live.uuidString])
        let laterActive = WebGrace.activePasses(now: Date().addingTimeInterval(11 * 60), suite: suite)
        XCTAssertTrue(laterActive.isEmpty, "expired passes are not republished")
    }

    // MARK: Capture inbox → WebTarget (dedupe, scope, re-track)

    func testCaptureIngestionCreatesDomainRule() {
        let ctx = makeContext()
        let suite = makeSuite()
        WebCaptureInbox.append(host: "www.Reddit.com", path: "/r/all", scope: WebMatchScope.domain, suite: suite)

        WebIngest.ingestCaptures(context: ctx, suite: suite)

        let targets = (try? ctx.fetch(FetchDescriptor<WebTarget>())) ?? []
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets.first?.host, "reddit.com", "host is normalized (lowercase, no www.)")
        XCTAssertEqual(targets.first?.matchScope, WebMatchScope.domain)
        XCTAssertEqual(targets.first?.path, "", "domain rules don't keep the captured path")
        XCTAssertTrue(WebCaptureInbox.drain(suite: suite).isEmpty, "ingestion drains the inbox")
    }

    func testCaptureIngestionKeepsPathForPageRules() {
        let ctx = makeContext()
        let suite = makeSuite()
        WebCaptureInbox.append(host: "reddit.com", path: "/r/all", scope: WebMatchScope.page, suite: suite)

        WebIngest.ingestCaptures(context: ctx, suite: suite)

        let t = ((try? ctx.fetch(FetchDescriptor<WebTarget>())) ?? []).first
        XCTAssertEqual(t?.matchScope, WebMatchScope.page)
        XCTAssertEqual(t?.path, "/r/all")
    }

    func testDuplicateCaptureRetracksInsteadOfDuplicating() {
        let ctx = makeContext()
        let suite = makeSuite()
        let existing = WebTarget(host: "reddit.com", displayName: "Reddit")
        existing.isTracked = false                      // was soft-untracked
        ctx.insert(existing); try? ctx.save()

        WebCaptureInbox.append(host: "reddit.com", path: "", scope: WebMatchScope.domain, suite: suite)
        WebIngest.ingestCaptures(context: ctx, suite: suite)

        let targets = (try? ctx.fetch(FetchDescriptor<WebTarget>())) ?? []
        XCTAssertEqual(targets.count, 1, "no duplicate rule")
        XCTAssertTrue(targets.first?.isTracked ?? false, "re-sharing re-tracks the rule")
    }


}
