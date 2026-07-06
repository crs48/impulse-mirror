import XCTest
import SwiftData
@testable import AttentionMirror

/// The web-tracking plumbing (0033): grace windows, capture ingestion and
/// dedupe, visit-slice stitching, and the outbox roundtrip — everything that
/// doesn't need Safari or a device.
@MainActor
final class WebTrackingTests: XCTestCase {

    /// A throwaway in-memory store so tests never touch the app's real database.
    private func makeContext() -> ModelContext {
        let schema = Schema([WebTarget.self, WebVisit.self, Attempt.self, Target.self, Reason.self])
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

    // MARK: Slice stitching — gaps split, overlap merges, kinds carry through

    private func slice(_ ruleId: UUID, start: Double, secs: Double,
                       tab: String = "t1", kind: String = "hidden") -> WebVisitOutbox.Slice {
        WebVisitOutbox.Slice(ruleId: ruleId, secs: secs,
                             at: Date(timeIntervalSince1970: start + secs), tab: tab, kind: kind)
    }

    func testStitchMergesSlicesWithinGap() {
        let id = UUID()
        // 0–100s, then 130–160s (30s gap < 60) → one visit covering both.
        let visits = WebIngest.stitch([
            slice(id, start: 0, secs: 100),
            slice(id, start: 130, secs: 30, kind: "pagehide"),
        ])[id] ?? []
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits.first?.seconds ?? 0, 130, accuracy: 0.01, "union of visible time, gap not counted")
        XCTAssertEqual(visits.first?.sliceCount, 2)
        XCTAssertEqual(visits.first?.endedReason, "pagehide")
    }

    func testStitchSplitsOnLargeGap() {
        let id = UUID()
        // 0–100s, then 300–400s (200s gap > 60) → two visits.
        let visits = WebIngest.stitch([
            slice(id, start: 0, secs: 100),
            slice(id, start: 300, secs: 100),
        ])[id] ?? []
        XCTAssertEqual(visits.count, 2)
        XCTAssertEqual(visits[0].startedAt, Date(timeIntervalSince1970: 0))
        XCTAssertEqual(visits[1].startedAt, Date(timeIntervalSince1970: 300))
    }

    func testStitchCountsOverlappingTabsOnce() {
        let id = UUID()
        // Two tabs on the same domain, 0–100 and 50–150 → 150s total, not 200.
        let visits = WebIngest.stitch([
            slice(id, start: 0, secs: 100, tab: "t1"),
            slice(id, start: 50, secs: 100, tab: "t2"),
        ])[id] ?? []
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits.first?.seconds ?? 0, 150, accuracy: 0.01, "overlap merged, not summed")
    }

    func testStitchKeepsRulesSeparate() {
        let a = UUID(), b = UUID()
        let result = WebIngest.stitch([slice(a, start: 0, secs: 10), slice(b, start: 0, secs: 20)])
        XCTAssertEqual(result[a]?.first?.seconds ?? 0, 10, accuracy: 0.01)
        XCTAssertEqual(result[b]?.first?.seconds ?? 0, 20, accuracy: 0.01)
    }

    // MARK: Visit ingestion — sensitive rules are excluded end to end

    func testIngestVisitsSkipsSensitiveRules() {
        let ctx = makeContext()
        let sensitive = WebTarget(host: "example.com", displayName: "example", isSensitive: true)
        let normal = WebTarget(host: "reddit.com", displayName: "Reddit")
        ctx.insert(sensitive); ctx.insert(normal); try? ctx.save()

        WebIngest.ingestVisits(context: ctx, slices: [
            slice(sensitive.id, start: 0, secs: 100),
            slice(normal.id, start: 0, secs: 100),
        ])

        let visits = (try? ctx.fetch(FetchDescriptor<WebVisit>())) ?? []
        XCTAssertEqual(visits.count, 1, "sensitive rule logged no visit")
        XCTAssertEqual(visits.first?.webTarget?.id, normal.id)
    }

    // MARK: Outbox — JSONL roundtrip survives junk lines

    func testOutboxAppendDrainRoundtrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("web-outbox-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("visits.jsonl")
        let id = UUID()

        WebVisitOutbox.append(["ruleId": id.uuidString, "secs": 12.5,
                               "at": 1000.0, "tab": "t1", "kind": "hidden"], fileURL: url)
        // A torn/corrupt line must cost one slice, not the drain.
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{corrupt\n".utf8))
        try handle.close()
        WebVisitOutbox.append(["ruleId": id.uuidString, "secs": 3.0,
                               "at": 1030.0, "tab": "t1", "kind": "pagehide"], fileURL: url)

        let slices = WebVisitOutbox.drain(fileURL: url)
        XCTAssertEqual(slices.count, 2)
        XCTAssertEqual(slices.first?.secs ?? 0, 12.5, accuracy: 0.01)
        XCTAssertEqual(slices.last?.kind, "pagehide")
        XCTAssertTrue(WebVisitOutbox.drain(fileURL: url).isEmpty, "drain truncates")
    }
}
