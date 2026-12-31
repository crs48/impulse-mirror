import XCTest
@testable import ImpulseMirror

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
        XCTAssertEqual(Surface.safariExt.rawValue, "safariExt")
        XCTAssertEqual(Surface.deepLink.rawValue, "deepLink")
        XCTAssertEqual(Surface.macAppOpen.rawValue, "macAppOpen")
        XCTAssertEqual(Surface.manual.rawValue, "manual")
        XCTAssertEqual(Surface.byHand.rawValue, "byHand")
        XCTAssertEqual(Surface.closeIntent.rawValue, "closeIntent")
        XCTAssertEqual(Surface.preview.rawValue, "preview")
        XCTAssertEqual(Surface.demoSeed.rawValue, "demoSeed")
        XCTAssertEqual(Set(Surface.allCases.map(\.rawValue)).count,
                       Surface.allCases.count, "raw values must stay distinct")
    }

    /// The counting rule, stated against the stored strings rather than the
    /// symbols, so it survives a rename of the enum cases. "appIntentAllApps"
    /// is no case of `Surface` (0064 retired the all-apps action) but stays in
    /// the sweep as a *legacy* string: a historical row must degrade to an
    /// unknown surface that still counts, not vanish from the mirror.
    func testOnlyTheNonReachSurfacesAreExcludedFromTheCount() {
        let surfaces = ["appIntent", "appIntentAllApps", "safariExt", "deepLink",
                        "macAppOpen", "manual", "byHand", "closeIntent",
                        "preview", "demoSeed"]
        let reaches = surfaces.map { Reach(at: Date(), surface: $0, intercepted: true) }

        let counted = MirrorStats.reaches(reaches).map(\.surface)
        XCTAssertFalse(counted.contains("manual"),
                       "a reflection started from the mirror is journaling, never a reach")
        XCTAssertFalse(counted.contains("closeIntent"),
                       "a session note answered after closing is not a reach (0087)")
        XCTAssertTrue(counted.contains("byHand"),
                      "\"I'm reaching for it\" is started from the mirror too, and it is one (0094)")
        XCTAssertEqual(counted.count, surfaces.count - 2,
                       "every other surface counts, including the demo ones")
    }

    func testInputMethodRawValuesAreExactlyThese() {
        XCTAssertEqual(InputMethod.typed.rawValue, "typed")
        XCTAssertEqual(InputMethod.spoken.rawValue, "spoken")
        XCTAssertEqual(InputMethod.mixed.rawValue, "mixed")
    }

    /// Stored on every `Target` that has ever been given a style, and read
    /// back through `Target.mirrorStyle`. Rename a case and every mirror set
    /// to it silently reverts to Standard — the intercept comes back for a
    /// user who had turned it off, which is the loudest possible regression
    /// this feature can produce.
    ///
    /// Deliberately behavioural rather than the names on the chips: the
    /// display copy took three passes to settle ("Full reflection", "Quiet
    /// question", "Notification only", Standard / Minimal / Silent) and the
    /// store must not follow copy around.
    func testMirrorStyleRawValuesAreExactlyThese() {
        XCTAssertEqual(MirrorStyle.screen.rawValue, "screen")
        XCTAssertEqual(MirrorStyle.notification.rawValue, "notification")
        XCTAssertEqual(MirrorStyle.count.rawValue, "count")
        XCTAssertEqual(MirrorStyle.allCases.count, 3, "three styles (0090)")
        XCTAssertEqual(MirrorStyle.default, .screen,
                       "a nil style must read as the shipped behaviour")
    }

    /// The onboarding step is persisted by raw value, and 0090 inserted one
    /// into the middle of the flow. String-backed precisely so an insertion
    /// cannot renumber the others.
    func testOnboardingStepRawValuesAreExactlyThese() {
        XCTAssertEqual(OnboardingProgress.Step.carousel.rawValue, "carousel")
        XCTAssertEqual(OnboardingProgress.Step.pickApp.rawValue, "pickApp")
        XCTAssertEqual(OnboardingProgress.Step.pickStyle.rawValue, "pickStyle")
        XCTAssertEqual(OnboardingProgress.Step.setup.rawValue, "setup")
    }

    /// The device-local answer to "will this phone deliver a notification",
    /// which the gate reads synchronously on every fire.
    func testNotificationAccessKeysAreExactlyThese() {
        XCTAssertEqual(NotificationAccess.allowedKey, "notifications.allowed")
        XCTAssertEqual(NotificationAccess.askedKey, "notifications.alertAsked")
    }

    /// The screen cooldown's settings (0094). Rename a length and everyone who
    /// chose it is quietly back on an hour; rename a key and every choice is.
    func testScreenCooldownValuesAreExactlyThese() {
        XCTAssertEqual(ScreenCooldown.Length.everyTime.rawValue, "everyTime")
        XCTAssertEqual(ScreenCooldown.Length.fifteenMinutes.rawValue, "fifteenMinutes")
        XCTAssertEqual(ScreenCooldown.Length.thirtyMinutes.rawValue, "thirtyMinutes")
        XCTAssertEqual(ScreenCooldown.Length.oneHour.rawValue, "oneHour")
        XCTAssertEqual(ScreenCooldown.Length.threeHours.rawValue, "threeHours")
        XCTAssertEqual(ScreenCooldown.Length.allCases.count, 5)
        XCTAssertEqual(ScreenCooldown.lengthKey, "screenCooldown.length")
        XCTAssertEqual(ScreenCooldown.quietAppKey, "screenCooldown.quietApp")
        XCTAssertEqual(ScreenCooldown.explainedKey, "screenCooldown.explained")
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
                                       platform: .iOS, cells: []).schema, 4,
                       "the server's zod schema pins the literal 4 (0061: cells "
                       + "gained a category so dating and news can bucket on device)")
    }

    /// Consent keys ARE the stored UserDefaults keys: change a raw value and a
    /// user's explicit opt-out silently reverts to the default.
    func testTelemetryConsentKeysAreExactlyThese() {
        XCTAssertEqual(TelemetryScope.operational.rawValue, "telemetry.operational")
        XCTAssertEqual(TelemetryScope.product.rawValue, "telemetry.product")
        XCTAssertEqual(TelemetryScope.research.rawValue, "telemetry.research")
    }

    /// The Pro beta gate's two ends of two channels (0075). Rename the
    /// UserDefaults key and every unlocked device silently relocks; rename the
    /// Info.plist key and `project.yml`'s `ProBetaCodeHash:` line feeds a key
    /// nobody reads — a permanently locked build that looks configured.
    func testProBetaKeysAreExactlyThese() {
        XCTAssertEqual(ProBeta.storageKey, "proBeta.unlocked")
        XCTAssertEqual(ProBeta.infoPlistKey, "ProBetaCodeHash")
    }

    /// The mode button's latch (0087). Rename the key and every prototype
    /// device silently reverts to before-mode.
    func testReflectionTimingKeyIsExactlyThis() {
        XCTAssertEqual(ReflectionTiming.storageKey, "reflectAfterClosing.enabled")
    }

    /// When and for which version we last asked for an App Store review
    /// (0094). Rename a key and everybody who was just asked is asked again.
    func testAppStoreReviewKeysAreExactlyThese() throws {
        let suiteName = "stored.values.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        AppStoreReview.Asked(at: Date(timeIntervalSince1970: 1_790_000_000), version: "1.2.3")
            .remember(in: defaults)
        XCTAssertEqual(defaults.double(forKey: "appStoreReview.askedAt"), 1_790_000_000)
        XCTAssertEqual(defaults.string(forKey: "appStoreReview.askedVersion"), "1.2.3")
        AppStoreReview.rememberLettingGo(at: Date(timeIntervalSince1970: 1_790_000_060), in: defaults)
        XCTAssertEqual(defaults.double(forKey: "appStoreReview.letGoAt"), 1_790_000_060)
    }

    /// Whether something other than the person opened the app the last time
    /// (0094). Rename it and somebody an automation has just brought in counts
    /// as having come by themselves.
    func testVisitKeyIsExactlyThis() {
        XCTAssertEqual(Visit.broughtInKey, "visit.broughtIn")
    }
}

/// The upgrade sweep (0055). Both of these keys record work already done, so
/// dropping them costs something real: a re-examined week can now mean a paid
/// model request, and a re-contributed week double-counts one device inside the
/// corpus's k-anonymity gate.
@MainActor
final class LegacyCarryForwardTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "legacy.carry.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// 0056 — the array became a `ReviewOutbox`, so the carry-across is now two
    /// hops: the pre-0055 singular key into the array, and the array into the
    /// outbox. Both matter for the same reason — a settled week that comes back
    /// unsettled is a paid model request the upgrade should not make.
    func testAConsideredWeekSurvivesBothKeyRenames() {
        defaults.set(["2026-07-19"], forKey: ReviewOutbox.legacyConsideredKey)
        let outbox = ReviewOutbox(defaults: defaults)
        XCTAssertFalse(outbox.isSettled("2026-07-19"))

        outbox.carryAcross()

        XCTAssertTrue(outbox.isSettled("2026-07-19"),
                      "the week stays settled, so the upgrade does not re-generate it")
        XCTAssertNil(defaults.stringArray(forKey: ReviewOutbox.legacyConsideredKey),
                     "the pre-0056 key is removed once read across")
    }

    func testCarryingAcrossTwiceIsANoOp() {
        defaults.set(["2026-07-19"], forKey: ReviewOutbox.legacyConsideredKey)
        let outbox = ReviewOutbox(defaults: defaults)
        outbox.carryAcross()
        outbox.carryAcross()
        XCTAssertEqual(outbox.records.count, 1)
    }

    func testAContributedWeekSurvivesTheKeyRename() {
        defaults.set("2026-W29", forKey: "research.lastContributedWeek")
        XCTAssertFalse(ResearchContribution.contributed("2026-W29", defaults))

        ResearchContribution.markContributed("2026-W29", defaults)

        XCTAssertTrue(ResearchContribution.contributed("2026-W29", defaults),
                      "the corpus must not receive this device-week twice")
    }

    func testContributedCarryForwardTwiceIsANoOp() {
        ResearchContribution.markContributed("2026-W29", defaults)
        ResearchContribution.markContributed("2026-W29", defaults)

        XCTAssertEqual(defaults.stringArray(forKey: ResearchContribution.contributedWeeksKey), ["2026-W29"])
    }
}
