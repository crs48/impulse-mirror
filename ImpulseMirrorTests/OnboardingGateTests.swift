import XCTest
import SwiftData
@testable import ImpulseMirror

/// The first-run gate's policy (0072, re-keyed on studies by 0082/0083 WP8).
/// The interesting assertions are about *priority*: a person with any study
/// row must never be walked through "pick your first app" again, whatever
/// the completion flag says, because the flag is the signal that can be lost
/// and the store is not — and a funnel in progress outranks even that,
/// because the purchase step mints the study row mid-flow.
@MainActor
final class OnboardingGateTests: XCTestCase {

    /// `OnboardingProgress` is a singleton over `UserDefaults.standard`, so
    /// these tests necessarily write to the host app's real defaults. Snapshot
    /// them and put them back, or a test run leaves `firstRun.*` behind and
    /// changes what the app does the next time it launches on that simulator —
    /// which is the sort of thing that turns up later as "onboarding did not
    /// show" and costs an hour.
    private static let keys = ["firstRun.completed", "firstRun.step",
                               "firstRun.setupTargetId", "firstRun.appName",
                               "firstRun.packId"]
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

    /// An in-memory store per test, on the live lineage — the gate reads
    /// `Study` rows now, which the legacy schema does not carry.
    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @discardableResult
    private func insertStudy(_ ctx: ModelContext,
                             state: StudyState = .purchased) throws -> Study {
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = Study(packId: "instagram", state: state)
        ctx.insert(study)
        study.target = target
        try ctx.save()
        return study
    }

    // MARK: - The branch switch

    /// THE GUARD. `forceEveryLaunch` presents onboarding on every launch so the
    /// flow can be iterated on without wiping the app; shipping it on would
    /// re-onboard every user on every cold start, forever.
    func testForceEveryLaunchIsOff() {
        XCTAssertFalse(OnboardingGate.forceEveryLaunch,
                       "forceEveryLaunch is on. Fine while you are working on the "
                       + "funnel; put it back to false before committing. To "
                       + "replay onboarding once, use Settings → Developer → "
                       + "Replay Onboarding instead.")
    }

    // MARK: - The data signal outranks the flag

    /// The v2 signal: any study row — live or history — means this person has
    /// been through the funnel's whole point, and re-onboarding them would
    /// offer to sell a first study to someone who already bought one.
    func testADeviceWithAnyStudyIsNeverOnboarded() throws {
        for state in [StudyState.purchased, .active, .archived] {
            let ctx = try makeContext()
            try insertStudy(ctx, state: state)

            OnboardingProgress.shared.completed = false
            OnboardingProgress.shared.step = .carousel
            defer { OnboardingProgress.shared.restart() }

            XCTAssertFalse(OnboardingGate.shouldPresent(ctx: ctx, forced: false),
                           "a device with a \(state) study must never be re-onboarded")
        }
    }

    /// The v2 *reversal* of 0072's mirror signal, asserted so nobody restores
    /// it: a v1 device with targets but no studies is exactly the device the
    /// study funnel exists for — mirrors alone must NOT suppress it.
    func testTargetsAloneDoNotSuppressOnboarding() throws {
        let ctx = try makeContext()
        ctx.insert(Target(displayName: "Instagram", urlScheme: "instagram://"))
        try ctx.save()

        OnboardingProgress.shared.completed = false
        OnboardingProgress.shared.step = .carousel
        defer { OnboardingProgress.shared.restart() }

        XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: false),
                      "a mirrors-only (v1) device goes through the study funnel")
    }

    func testAnEmptyStoreHasNoStudies() throws {
        XCTAssertFalse(OnboardingGate.hasStudies(ctx: try makeContext()))
    }

    // MARK: - A run in progress outranks the data

    /// The purchase step mints the `Study` row in the *middle* of the flow, so
    /// from that moment "this device has a study" is true while onboarding is
    /// still running. Without this signal, anyone interrupted between paying
    /// and finishing the automation walk was dropped on the home screen with
    /// a paid week that never begins and no way back to the walk that starts
    /// it.
    func testAnInterruptedRunResumesEvenThoughAStudyExists() throws {
        let ctx = try makeContext()
        try insertStudy(ctx, state: .purchased)

        let progress = OnboardingProgress.shared
        progress.completed = false
        progress.advance(to: .setup)
        defer { progress.restart() }

        XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: false),
                      "onboarding must resume, not be swallowed by its own Study row")
    }

    /// A finished run leaves `step` at its last value forever, so "in
    /// progress" has to mean started AND not finished, not merely "past the
    /// carousel".
    func testAFinishedRunIsNotInProgress() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        progress.completed = true
        defer { progress.restart() }

        XCTAssertFalse(OnboardingGate.isInProgress)
    }

    /// Every funnel step past the carousel is a resume point — the whole
    /// resume matrix's gate half in one walk.
    func testEveryStepPastTheCarouselResumes() throws {
        let ctx = try makeContext()
        let progress = OnboardingProgress.shared
        defer { progress.restart() }

        for step in OnboardingProgress.Step.allCases where step != .carousel {
            progress.completed = false
            progress.step = step
            XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: false),
                          "killed at \(step.rawValue), the funnel must resume there")
        }
    }

    // MARK: - Completion by deed (step 5's verified fire)

    /// The recorded firing IS step 5 succeeding — and in the funnel it is
    /// also day 0's starting gun: the purchased study must be active, with a
    /// day-aligned seven-day window, by the time the flag flips.
    func testAVerifiedFireCompletesSetupAndBeginsTheStudy() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let study = try insertStudy(ctx, state: .purchased)
        let targetId = try XCTUnwrap(study.target?.id)

        let progress = OnboardingProgress.shared
        progress.completed = false
        progress.step = .setup
        progress.setupTargetId = targetId
        defer {
            progress.restart()
            AutomationVerification.forget(targetId: targetId)
        }

        AutomationVerification.recordFired(targetId: targetId)
        OnboardingGate.completeIfSetupFinished(store: store)

        XCTAssertTrue(progress.completed)
        XCTAssertEqual(study.stateKind, .active,
                       "day 0 begins at verification; a paid week never waits on a tap")
        let day0 = Calendar.current.startOfDay(for: Date())
        XCTAssertEqual(study.startsAt, day0,
                       "the window is day-aligned so the triggering reach counts")
        XCTAssertEqual(study.endsAt,
                       Calendar.current.date(byAdding: .day, value: 7, to: day0))
    }

    /// No fire, no completion — the resume matrix's purchased-unconfigured
    /// row: the credit is safe and the walk is still owed.
    func testNoFireLeavesSetupPendingAndTheStudyPurchased() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let study = try insertStudy(ctx, state: .purchased)
        let targetId = try XCTUnwrap(study.target?.id)

        let progress = OnboardingProgress.shared
        progress.completed = false
        progress.step = .setup
        progress.setupTargetId = targetId
        defer { progress.restart() }

        OnboardingGate.completeIfSetupFinished(store: store)

        XCTAssertFalse(progress.completed)
        XCTAssertEqual(study.stateKind, .purchased, "the credit must not move")
    }

    /// A fire recorded while the funnel is on an earlier step must not
    /// complete anything — only the setup step reads the signal.
    func testAFireOutsideTheSetupStepCompletesNothing() throws {
        let ctx = try makeContext()
        let store = StudyStore(context: ctx)
        let study = try insertStudy(ctx, state: .purchased)
        let targetId = try XCTUnwrap(study.target?.id)

        let progress = OnboardingProgress.shared
        progress.completed = false
        progress.step = .purchase
        progress.setupTargetId = targetId
        defer {
            progress.restart()
            AutomationVerification.forget(targetId: targetId)
        }

        AutomationVerification.recordFired(targetId: targetId)
        OnboardingGate.completeIfSetupFinished(store: store)

        XCTAssertFalse(progress.completed)
    }

    // MARK: - The override rewinds

    /// What "present onboarding on every launch" has to mean. Without the
    /// rewind it meant "resume at whichever screen was last reached", which
    /// pinned a device to the last screen anyone reached and hid every screen
    /// before it.
    func testTheOverrideRewindsToTheCarousel() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        progress.setupTargetId = UUID()
        progress.recordChoice(appName: "Instagram", packId: "instagram")
        defer { progress.restart() }

        OnboardingGate.rewindIfForced(forced: true)

        XCTAssertEqual(progress.step, .carousel)
        XCTAssertNil(progress.setupTargetId)
        XCTAssertNil(progress.chosenAppName)
        XCTAssertNil(progress.chosenPackId)
    }

    /// And it must stay a no-op once the override is gone, or a real user is
    /// thrown back to page one every time they return from Shortcuts — which
    /// is the shipping path, so this is the half that matters.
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
    /// and `-previewOnboarding` buy.
    func testTheOverridePresentsEvenWithAStudyAndACompletedFlag() throws {
        let ctx = try makeContext()
        try insertStudy(ctx, state: .archived)
        OnboardingProgress.shared.completed = true
        defer { OnboardingProgress.shared.completed = false }

        XCTAssertTrue(OnboardingGate.shouldPresent(ctx: ctx, forced: true))
    }

    /// The state the data signal cannot represent: walked the funnel and
    /// declined at the paywall, so there is no Study — and must still not be
    /// onboarded again ("Not yet" completes onboarding without one, 0082).
    func testSomeoneWhoDeclinedIsNotOnboardedAgain() throws {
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
