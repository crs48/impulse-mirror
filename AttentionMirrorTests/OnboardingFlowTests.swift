import XCTest
import SwiftData
@testable import AttentionMirror

/// The flow's non-visual contracts (0072): the step that has to survive the
/// trip to Shortcuts, and the one place a Mirror gets created.
@MainActor
final class OnboardingFlowTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV3.self),
                                           configurations: config)
        return ModelContext(container)
    }

    private func entry(_ name: String) throws -> SchemeRegistry.Entry {
        try XCTUnwrap(SchemeRegistry.known.first { $0.name == name })
    }

    // MARK: - The shortlist is real

    /// The picker reads its five out of the catalog rather than hardcoding
    /// them, so a rename or a scheme fix reaches this screen too. If one of
    /// these ever leaves `SchemeRegistry`, the row silently disappears from
    /// the most important screen in the product.
    func testTheShortlistAppsAllExistInTheCatalog() {
        for name in ["Reddit", "Instagram", "TikTok", "YouTube", "X"] {
            XCTAssertNotNil(SchemeRegistry.known.first { $0.name == name },
                            "\(name) is on the onboarding shortlist but not in the catalog")
        }
    }

    // MARK: - Creating the first Mirror

    func testTrackingCreatesOneTarget() throws {
        let ctx = try makeContext()
        let target = MirrorCreation.track(try entry("Reddit"), in: ctx)

        XCTAssertEqual(target.displayName, "Reddit")
        XCTAssertTrue(target.isTracked)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1)
    }

    /// Tracking the same app twice must not mint a second row — and above all
    /// must not mint a second **UUID**. Shortcuts automations pin `Target.id`
    /// forever (0065), so a duplicate would leave the user's automation
    /// pointing at a Mirror nothing else refers to.
    func testTrackingTwiceReusesTheRowAndItsUUID() throws {
        let ctx = try makeContext()
        let first = MirrorCreation.track(try entry("Reddit"), in: ctx)
        let id = first.id

        let second = MirrorCreation.track(try entry("Reddit"), in: ctx)

        XCTAssertEqual(second.id, id, "a target's UUID is a permanent public identifier")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1)
    }

    /// Untracking is soft (0016): the row and its history stay. Re-tracking
    /// has to revive that row rather than start a new one beside it.
    func testRetrackingRevivesTheUntrackedRow() throws {
        let ctx = try makeContext()
        let first = MirrorCreation.track(try entry("Instagram"), in: ctx)
        first.isTracked = false
        try ctx.save()

        let again = MirrorCreation.track(try entry("Instagram"), in: ctx)

        XCTAssertEqual(again.id, first.id)
        XCTAssertTrue(again.isTracked)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 1)
    }

    // MARK: - The step survives the trip to Shortcuts

    /// The whole reason the step is persisted: the setup page sends the user
    /// out to Shortcuts, and iOS may kill the app while they are gone.
    func testTheStepAndItsTargetRoundTripThroughDefaults() {
        let progress = OnboardingProgress.shared
        defer { progress.restart() }

        let id = UUID()
        progress.advance(to: .setup)
        progress.setupTargetId = id

        XCTAssertEqual(UserDefaults.standard.string(forKey: "firstRun.step"), "setup")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "firstRun.setupTargetId"),
                       id.uuidString)
    }

    /// `String`-backed on purpose. A raw value that means something cannot be
    /// silently renumbered by inserting a case — which an `Int`-backed enum
    /// would do, resuming a user at the wrong screen after an update.
    func testStepRawValuesAreExactlyThese() {
        XCTAssertEqual(OnboardingProgress.Step.carousel.rawValue, "carousel")
        XCTAssertEqual(OnboardingProgress.Step.pickApp.rawValue, "pickApp")
        XCTAssertEqual(OnboardingProgress.Step.setup.rawValue, "setup")
        XCTAssertEqual(OnboardingProgress.Step.allCases.count, 3)
    }

    /// A value written by a build with a different vocabulary must clamp to
    /// the start rather than trap. `Step.init(rawValue:)` is what the class
    /// uses on load, so this pins the behaviour it depends on.
    func testAnUnknownStoredStepClampsToTheCarousel() {
        XCTAssertNil(OnboardingProgress.Step(rawValue: "demo"),
                     "an unknown raw value must not resolve, so load falls back")
    }

    func testRestartRewindsEverything() {
        let progress = OnboardingProgress.shared
        progress.advance(to: .setup)
        progress.setupTargetId = UUID()
        progress.completed = true

        progress.restart()

        XCTAssertEqual(progress.step, .carousel)
        XCTAssertNil(progress.setupTargetId)
        XCTAssertFalse(progress.completed)
    }
}
