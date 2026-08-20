import XCTest
import SwiftData
@testable import AttentionMirror

/// The first-run gate's policy (0072). The interesting assertions are about
/// *priority*: a person with Mirrors must never be asked to create their
/// first one, whatever the completion flag says, because the flag is the
/// signal that can be lost and the store is not.
@MainActor
final class OnboardingGateTests: XCTestCase {

    /// `OnboardingProgress` is a singleton over `UserDefaults.standard`, so
    /// these tests necessarily write to the host app's real defaults. Snapshot
    /// them and put them back, or a test run leaves `firstRun.*` behind and
    /// changes what the app does the next time it launches on that simulator —
    /// which is the sort of thing that turns up later as "onboarding did not
    /// show" and costs an hour.
    private static let keys = ["firstRun.completed", "firstRun.step",
                               "firstRun.setupTargetId"]
    private var saved: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        saved = Self.keys.reduce(into: [:]) { out, key in
            out[key] = UserDefaults.standard.object(forKey: key)
        }
    }

    override func tearDown() {
        for key in Self.keys {
            if let value = saved[key] {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        super.tearDown()
    }

    /// An in-memory store per test, so "has Mirrors" is a fact this test
    /// controls rather than whatever the host app's store happens to hold.
    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV4.self),
                                           configurations: config)
        return ModelContext(container)
    }

    // MARK: - The branch switch

    /// THE GUARD. `forceEveryLaunch` presents onboarding on every launch so the
    /// flow can be iterated on without wiping the app; shipping it on would
    /// re-onboard every user on every cold start, forever.
    ///
    /// This was skipped while 0072 was in flight, which is the only condition
    /// under which a test may assert something the branch it lives on
    /// contradicts. The skip is gone with the branch switch, so leaving the
    /// constant on now fails here — and the failure message says what to do,
    /// because whoever trips it will be mid-iteration and not expecting it.
    func testForceEveryLaunchIsOff() {
        XCTAssertFalse(OnboardingGate.forceEveryLaunch,
                       "forceEveryLaunch is on. Fine while you are working on the "
                       + "carousel; put it back to false before committing. To "
                       + "replay onboarding once, use Settings → Developer → "
                       + "Replay Onboarding instead.")
    }

    // MARK: - The data signal outranks the flag

    func testADeviceWithMirrorsIsNeverOnboarded() throws {
        let ctx = try makeContext()
        ctx.insert(Target(displayName: "Instagram", urlScheme: "instagram://"))
        try ctx.save()

        OnboardingProgress.shared.completed = false
        defer { OnboardingProgress.shared.completed = false }

        XCTAssertFalse(OnboardingGate.shouldPresent(ctx: ctx, forced: false),
                       "a person with Mirrors must never be asked to make their first")
    }

    /// Untracking is soft (0016) — the row and its history stay — so an
    /// untracked target is still someone who has been here before.
    func testAnUntrackedMirrorStillCountsAsHavingBeenHere() throws {
        let ctx = try makeContext()
        let t = Target(displayName: "Instagram", urlScheme: "instagram://")
        t.isTracked = false
        ctx.insert(t)
        try ctx.save()

        XCTAssertTrue(OnboardingGate.hasMirrors(ctx: ctx))
    }

    func testAnEmptyStoreHasNoMirrors() throws {
        XCTAssertFalse(OnboardingGate.hasMirrors(ctx: try makeContext()))
    }

    // MARK: - A run in progress outranks the data

    /// The picker creates the `Target` in the *middle* of the flow, so from
    /// that moment "this device has Mirrors" is true while onboarding is still
    /// running. Before this signal existed, anyone interrupted between picking
    /// an app and finishing its automation was dropped on the home screen with
    /// a Mirror that never fires, and no way back to the walk that fixes it.
    func testAnInterruptedRunResumesEvenThoughAMirrorExists() throws {
        let ctx = try makeContext()
        ctx.insert(Target(displayName: "Reddit", urlScheme: "reddit://"))
        try ctx.save()

        let progress = OnboardingProgress.shared
        progress.completed = false
        progress.advance(to: .setup)
        defer { progress.restart() }

        XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: false),
                      "onboarding must resume, not be swallowed by its own Target")
    }

    /// The other side of it: someone who never onboarded and added apps from
    /// Settings is not mid-run, and must not be pulled into the flow.
    func testAddingAppsFromSettingsIsNotARunInProgress() throws {
        let ctx = try makeContext()
        ctx.insert(Target(displayName: "Reddit", urlScheme: "reddit://"))
        try ctx.save()

        let progress = OnboardingProgress.shared
        progress.completed = false
        progress.step = .carousel
        defer { progress.restart() }

        XCTAssertFalse(OnboardingGate.shouldPresent(ctx: ctx, forced: false))
    }

    /// A finished run leaves `step` at `.setup` forever, so "in progress" has
    /// to mean started AND not finished, not merely "past the carousel".
    func testAFinishedRunIsNotInProgress() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        progress.completed = true
        defer { progress.restart() }

        XCTAssertFalse(OnboardingGate.isInProgress)
    }

    // MARK: - The override rewinds

    /// What "present onboarding on every launch" has to mean. Without the
    /// rewind it meant "resume at whichever screen was last reached", which
    /// pinned a device to the Shortcuts page and hid every screen before it —
    /// exactly the report this test exists for.
    func testTheOverrideRewindsToTheCarousel() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        progress.setupTargetId = UUID()
        defer { progress.restart() }

        OnboardingGate.rewindIfForced(forced: true)

        XCTAssertEqual(progress.step, .carousel)
        XCTAssertNil(progress.setupTargetId)
    }

    /// And it must stay a no-op once the override is gone, or a real user is
    /// thrown back to page one every time they return from Shortcuts — which
    /// is now the shipping path, so this is the half that matters.
    func testTheRewindDoesNothingWithoutAnOverride() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        defer { progress.restart() }

        OnboardingGate.rewindIfForced(forced: false)

        XCTAssertEqual(progress.step, .setup, "a real run must keep its place")
    }

    // MARK: - The flag, when there is no data to go on

    func testAFreshDeviceIsOnboarded() throws {
        let ctx = try makeContext()
        OnboardingProgress.shared.completed = false
        defer { OnboardingProgress.shared.completed = false }

        XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: false))
    }

    /// Signal 1 outranks both of the others: this is what the branch switch
    /// and `-previewOnboarding` buy, and it is the one assertion that must
    /// keep passing after the constant is flipped off.
    func testTheOverridePresentsEvenWithMirrorsAndACompletedFlag() throws {
        let ctx = try makeContext()
        ctx.insert(Target(displayName: "Instagram", urlScheme: "instagram://"))
        try ctx.save()
        OnboardingProgress.shared.completed = true
        defer { OnboardingProgress.shared.completed = false }

        XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: true))
    }

    /// The state the data signal cannot represent: walked the flow, skipped
    /// setup, so there is no Target — and must still not be onboarded again.
    func testSomeoneWhoSkippedIsNotOnboardedAgain() throws {
        let ctx = try makeContext()
        OnboardingProgress.shared.completed = true
        defer { OnboardingProgress.shared.completed = false }

        XCTAssertFalse(OnboardingGate.shouldPresent(ctx: ctx, forced: false))
    }

    // MARK: - The replay channel

    /// The developer panel clears the flag *and* asks the root to re-present,
    /// because the root reads the gate once at launch. A counter, so a second
    /// replay while the flow is open still registers.
    func testReplayRequestsAccumulate() {
        let before = OnboardingPresenter.shared.replayRequests
        OnboardingPresenter.shared.present()
        OnboardingPresenter.shared.present()
        XCTAssertEqual(OnboardingPresenter.shared.replayRequests, before + 2)
    }

    func testRestartClearsTheCompletionFlag() {
        OnboardingProgress.shared.completed = true
        OnboardingProgress.shared.restart()
        XCTAssertFalse(OnboardingProgress.shared.completed)
    }
}
