import XCTest
@testable import AttentionMirror

/// The values that outlive the process, pinned as literal text (0055 audit).
///
/// Every other test in the suite refers to these through the Swift symbol, on
/// BOTH sides of its assertions — so renaming a case renames the expectation
/// with it and the suite stays green while rows already written to disk start
/// meaning something else. These assertions are deliberately dumb: they spell
/// the strings out, so a rename has to come here and be argued with.
@MainActor
final class StoredValueTests: XCTestCase {

    /// Stored on every `Reach` row, and the counting rule turns on it: a
    /// `manual` reach is journaling and must never count. Rename a case and
    /// every historical row silently changes category — in the mirror, the
    /// weekly digest, the export, and the research corpus.
    func testSurfaceRawValuesAreExactlyThese() {
        XCTAssertEqual(Surface.appIntent.rawValue, "appIntent")
        XCTAssertEqual(Surface.appIntentAllApps.rawValue, "appIntentAllApps")
        XCTAssertEqual(Surface.safariExt.rawValue, "safariExt")
        XCTAssertEqual(Surface.deepLink.rawValue, "deepLink")
        XCTAssertEqual(Surface.macAppOpen.rawValue, "macAppOpen")
        XCTAssertEqual(Surface.manual.rawValue, "manual")
        XCTAssertEqual(Surface.onboardingDemo.rawValue, "onboardingDemo")
        XCTAssertEqual(Surface.preview.rawValue, "preview")
        XCTAssertEqual(Surface.demoSeed.rawValue, "demoSeed")
        XCTAssertEqual(Set(Surface.allCases.map(\.rawValue)).count,
                       Surface.allCases.count, "raw values must stay distinct")
    }

    /// The counting rule, stated against the stored string rather than the
    /// symbol, so it survives a rename of the enum case.
    func testOnlyManualSurfacedReachesAreExcludedFromTheCount() {
        let surfaces = ["appIntent", "appIntentAllApps", "safariExt", "deepLink",
                        "macAppOpen", "manual", "onboardingDemo", "preview", "demoSeed"]
        let reaches = surfaces.map { Reach(at: Date(), surface: $0, intercepted: true) }

        let counted = MirrorStats.reaches(reaches).map(\.surface)
        XCTAssertFalse(counted.contains("manual"),
                       "a reflection started from the mirror is journaling, never a reach")
        XCTAssertEqual(counted.count, surfaces.count - 1,
                       "every other surface counts, including the demo ones")
    }

    func testInputMethodRawValuesAreExactlyThese() {
        XCTAssertEqual(InputMethod.typed.rawValue, "typed")
        XCTAssertEqual(InputMethod.spoken.rawValue, "spoken")
        XCTAssertEqual(InputMethod.mixed.rawValue, "mixed")
    }

    /// Persisted inside every stored weekly review and re-matched by raw value
    /// on load: a rename silently swaps a saved week's copy for template text.
    func testCardKindRawValuesAreExactlyThese() {
        XCTAssertEqual(CardKind.essay.rawValue, "essay")
        XCTAssertEqual(CardKind.topApp.rawValue, "topApp")
        XCTAssertEqual(CardKind.clock.rawValue, "clock")
        XCTAssertEqual(CardKind.ownWords.rawValue, "ownWords")
        XCTAssertEqual(CardKind.archetype.rawValue, "archetype")
        XCTAssertEqual(CardKind.allCases.count, 5, "the deck is five kinds (0054)")
    }

    /// Also persisted per stored review, and doubles as the displayed label.
    func testArchetypeRawValuesAreExactlyThese() {
        XCTAssertEqual(Set(Archetype.allCases.map(\.rawValue)), [
            "Midnight Scroller", "Morning Checker", "Boredom Artist",
            "Channel Surfer", "Creature of Habit", "The Ghost",
            "One App Wonder", "The Regular", "Free Spirit",
            "Repeat Customer", "Weekend Warrior",
        ])
    }

    /// The web match scope crosses into the extension's JavaScript, which
    /// compares against its own hardcoded string.
    func testWebMatchScopeValuesAreExactlyThese() {
        XCTAssertEqual(WebMatchScope.domain, "domain")
        XCTAssertEqual(WebMatchScope.page, "page")
    }

    /// Wire and file format versions. Each is a promise to something outside
    /// this process: the corpus server, and whatever reads a user's export.
    func testFormatVersionsAreExactlyThese() {
        XCTAssertEqual(ResearchPayload(week: "2026-W30", appVersion: "0.1.0",
                                       platform: .iOS, cells: []).schema, 2,
                       "the server's zod schema pins the literal 2")
    }

    /// Consent keys ARE the stored UserDefaults keys: change a raw value and a
    /// user's explicit opt-out silently reverts to the default.
    func testTelemetryConsentKeysAreExactlyThese() {
        XCTAssertEqual(TelemetryScope.operational.rawValue, "telemetry.operational")
        XCTAssertEqual(TelemetryScope.product.rawValue, "telemetry.product")
        XCTAssertEqual(TelemetryScope.research.rawValue, "telemetry.research")
    }
}
