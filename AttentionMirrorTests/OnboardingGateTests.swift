import XCTest
import SwiftData
@testable import AttentionMirror

/// The first-run gate's policy (0072). The interesting assertions are about
/// *priority*: a person with Mirrors must never be asked to create their
/// first one, whatever the completion flag says, because the flag is the
/// signal that can be lost and the store is not.
@MainActor
final class OnboardingGateTests: XCTestCase {

    /// An in-memory store per test, so "has Mirrors" is a fact this test
    /// controls rather than whatever the host app's store happens to hold.
    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV3.self),
                                           configurations: config)
        return ModelContext(container)
    }

    // MARK: - The branch switch

    /// THE MERGE GUARD. `forceEveryLaunch` presents onboarding on every launch
    /// so the flow can be iterated on without wiping the app; shipping it would
    /// re-onboard every user on every cold start, forever.
    ///
    /// It is skipped on the 0072 branch and ONLY there. Un-skip it in the same
    /// commit that flips the constant — that pairing is the whole point, and a
    /// deleted test would not come back at all.
    func testForceEveryLaunchIsOffBeforeMerge() throws {
        try XCTSkipIf(OnboardingGate.forceEveryLaunch,
                      "0072 branch: forceEveryLaunch is deliberately on. Flip it "
                      + "to false and delete this skip in the same commit.")
        XCTAssertFalse(OnboardingGate.forceEveryLaunch)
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
