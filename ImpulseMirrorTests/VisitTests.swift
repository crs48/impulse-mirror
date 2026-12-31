import XCTest
@testable import ImpulseMirror

/// Whose visit is it? (0094) Every way the app can come to the front, against
/// the owner's rule: nobody is asked for a review when we stepped in between
/// them and something else.
///
/// What cannot be tested here is iOS doing the bringing forward. Shortcuts
/// automations do not run in a simulator, and a `UNNotificationResponse`
/// cannot be constructed.
@MainActor
final class VisitTests: XCTestCase {

    private let center = NotificationCenter()
    private let suiteName = "visit.tests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private var inFront = true
    private var standing: String?
    private lazy var visit = freshStart()

    override func setUp() {
        super.setUp()
        resetTheApps()
    }

    override func tearDown() {
        resetTheApps()
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// The wiring tests at the end go through the app's own instances.
    private func resetTheApps() {
        ReflectionRouter.shared.clear()
        UserDefaults.standard.removeObject(forKey: Visit.broughtInKey)
        Visit.shared.wentToBackground()
    }

    /// The app in a new process on the same phone.
    private func freshStart() -> Visit {
        Visit(center: center, defaults: defaults,
              inFront: { [unowned self] in inFront },
              standingSurface: { [unowned self] in standing })
    }

    /// As if nothing had ever brought them in.
    private func startOver() {
        defaults.removeObject(forKey: Visit.broughtInKey)
        visit = freshStart()
    }

    private func leave() {
        inFront = false
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    private func comeToFront() {
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        inFront = true
    }

    /// The lock button and the unlock. To the app they look exactly like going
    /// home and tapping the icon, which is what makes this hard.
    private func lockAndUnlock() {
        leave()
        comeToFront()
    }

    /// Control Center, a permission alert.
    private func passThroughInactive() {
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    private struct Declined: Error {}

    // MARK: - Their own

    func testOpeningTheAppFromItsIconIsTheirOwn() {
        XCTAssertTrue(visit.isTheirOwn, "a cold launch by hand")
        leave()
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn, "a warm one, or the app switcher")
    }

    func testInactiveChangesNothing() {
        passThroughInactive()
        XCTAssertTrue(visit.isTheirOwn)
        visit.presenting("appIntent")
        passThroughInactive()
        XCTAssertFalse(visit.isTheirOwn, "nobody went anywhere, so the visit has not ended")
    }

    // MARK: - Brought in

    private var waysIn: [(String, () async -> Void)] {
        [("an automation", { await self.visit.whileBroughtForward { self.comeToFront() } }),
         ("a link", { self.comeToFront(); self.visit.cameByLink() }),
         ("a notification", { self.visit.answeredNotification(opensApp: true); self.comeToFront() })]
    }

    /// The owner's rule is about somebody who opened the app on purpose, and
    /// unlocking a phone that shows it is not that. Nor is iOS starting the app
    /// again because it had ended it under the lock.
    func testUnlockingThePhoneIsNotOpeningTheApp() async {
        for (name, bringIn) in waysIn {
            startOver()
            leave()
            await bringIn()
            XCTAssertFalse(visit.isTheirOwn, name)
            for _ in 1...3 {
                lockAndUnlock()
                passThroughInactive()
                visit.presenting("manual")
                XCTAssertFalse(visit.isTheirOwn, "\(name), then a lock")
            }
            visit = freshStart()
            XCTAssertFalse(visit.isTheirOwn, "\(name), then a lock that ended the app")
        }
    }

    func testItIsTheirsAgainOnceTheyHaveBeenSomewhereElse() async {
        let elsewhere: [(String, () -> Void)] = [
            ("we sent them on", { self.visit.sendingOn { _ in }(true); self.leave() }),
            ("they opened an app, and we stayed behind it", { self.leave(); self.visit.anotherAppOpened() }),
        ]
        for (name, go) in elsewhere {
            for (way, bringIn) in waysIn {
                startOver()
                leave()
                await bringIn()
                go()
                comeToFront()
                XCTAssertTrue(visit.isTheirOwn, "\(way), then \(name)")
                lockAndUnlock()
                XCTAssertTrue(visit.isTheirOwn, "it stays theirs over a lock")
                XCTAssertTrue(freshStart().isTheirOwn, "and in a new process")
            }
        }
    }

    /// With the app in front, the automation did not run behind another one.
    func testAnAutomationThatRunsWhileTheyAreWithUsProvesNothing() {
        visit.cameByLink()
        visit.anotherAppOpened()
        lockAndUnlock()
        XCTAssertFalse(visit.isTheirOwn)
    }

    func testAnAppThatWillNotOpenLeavesThemWhereTheyWere() {
        for broughtIn in [true, false] {
            startOver()
            if broughtIn { visit.cameByLink() }
            var answer: Bool?
            visit.sendingOn { answer = $0 }(false)
            XCTAssertEqual(answer, false, "the caller hears about it either way")
            XCTAssertFalse(visit.isTheirOwn)
            lockAndUnlock()
            XCTAssertEqual(visit.isTheirOwn, !broughtIn, "they never left, so whoever opened the app still counts")
        }
    }

    // MARK: - Reflections

    /// One surface is allowed and everything else spoils, including a surface
    /// this build has never heard of. `byHand` spoils as well: they named the
    /// thing they are about to do, and we are a step between them and it.
    func testOnlyWriteAReflectionKeepsTheVisitTheirs() {
        let surfaces = Surface.allCases.map(\.rawValue)
            + ["appIntentIncomplete", "appIntentAllApps", "something new", ""]
        for surface in surfaces {
            startOver()
            visit.presenting(surface)
            XCTAssertEqual(visit.isTheirOwn, surface == "manual", surface)
        }
    }

    /// Nothing brought them in, so the question only counts for its own visit.
    func testAQuestionSpoilsTheVisitItCutsInto() {
        visit.presenting("byHand")
        passThroughInactive()
        visit.presenting("manual")
        XCTAssertFalse(visit.isTheirOwn, "looking around afterwards does not make it theirs")
        leave()
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn, "they had opened the app themselves")
    }

    /// Leaving with the question still up and coming back to it is not a fresh
    /// start: what they see first is still the automation's question.
    func testAQuestionStillUpOnReturnSpoilsThatVisitToo() {
        visit.presenting("appIntent")
        standing = "appIntent"
        leave()
        comeToFront()
        XCTAssertFalse(visit.isTheirOwn)

        standing = nil
        leave()
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn, "a question that went away on leaving is not in the way")

        standing = "manual"
        leave()
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn, "their own words, still being written")
    }

    // MARK: - The automation

    func testAnAutomationSpoilsTheVisitFromBeforeItArrives() async {
        leave()
        await visit.whileBroughtForward {
            XCTAssertFalse(visit.isTheirOwn)
            comeToFront()
            XCTAssertFalse(visit.isTheirOwn, "arrived, and the question is not up yet")
        }
        XCTAssertFalse(visit.isTheirOwn, "between the answer and the question")
    }

    func testAnAutomationInTheMiddleOfTheirOwnVisitSpoilsIt() async {
        XCTAssertTrue(visit.isTheirOwn)
        await visit.whileBroughtForward { XCTAssertFalse(visit.isTheirOwn) }
        XCTAssertFalse(visit.isTheirOwn)
    }

    /// They leave us for an app that has a mirror, and its automation speaks
    /// up before our own visit has finished ending.
    func testTheOldVisitEndingLateDoesNotWipeTheArrival() async {
        await visit.whileBroughtForward {
            leave()
            XCTAssertFalse(visit.isTheirOwn)
            comeToFront()
            XCTAssertFalse(visit.isTheirOwn)
        }
        XCTAssertFalse(visit.isTheirOwn)
    }

    func testAnEscalationThatFailsLeavesNoMark() async {
        leave()
        do {
            try await visit.whileBroughtForward {
                XCTAssertFalse(visit.isTheirOwn)
                throw Declined()
            }
            XCTFail("the intent has to hear about it")
        } catch {
            XCTAssertTrue(error is Declined)
        }
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn, "nothing brought them here but themselves")
    }

    func testAnEscalationThatFailsWhileTheyAreWithUsSpoilsThatVisit() async {
        try? await visit.whileBroughtForward { throw Declined() }
        XCTAssertFalse(visit.isTheirOwn, "it still cut in")
        leave()
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn, "and nothing brought them here")
    }

    func testOneFailedArrivalDoesNotClearAnother() async {
        leave()
        await visit.whileBroughtForward {
            try? await visit.whileBroughtForward { throw Declined() }
            XCTAssertFalse(visit.isTheirOwn)
        }
    }

    // MARK: - Notifications

    func testAReplyTypedIntoANotificationSaysNothingAboutTheNextVisit() {
        leave()
        visit.answeredNotification(opensApp: false)
        comeToFront()
        XCTAssertTrue(visit.isTheirOwn)

        visit.answeredNotification(opensApp: false)
        XCTAssertFalse(visit.isTheirOwn, "typed over our own screen, it is in this visit")
    }

    // MARK: - What only belongs in a visit of their own

    func testWhatWasShownBecauseItIsTheirsGoesOnceItIsNot() {
        let endings: [(String, () -> Void)] = [
            ("a question cut in", { self.visit.presenting("appIntent") }),
            ("a link", { self.visit.cameByLink() }),
            ("on to another app", { self.visit.sendingOn { _ in }(true) }),
            ("a notification", { self.visit.answeredNotification(opensApp: true) }),
        ]
        for (name, end) in endings {
            startOver()
            var gone = 0
            visit.onceNoLongerTheirs { gone += 1 }
            passThroughInactive()
            visit.presenting("manual")
            lockAndUnlock()
            XCTAssertEqual(gone, 0, "still theirs, over a lock too: \(name)")
            end()
            XCTAssertEqual(gone, 1, name)
            end()
            lockAndUnlock()
            XCTAssertEqual(gone, 1, "once: \(name)")
        }
    }

    func testItGoesBeforeAnAutomationArrivesNotAfter() async {
        var gone = 0
        visit.onceNoLongerTheirs { gone += 1 }
        leave()
        XCTAssertEqual(gone, 0)
        await visit.whileBroughtForward { XCTAssertEqual(gone, 1) }
        XCTAssertEqual(gone, 1)
        visit.onceNoLongerTheirs { gone += 1 }
        XCTAssertEqual(gone, 2, "too late to be shown at all, so it goes at once")
    }

    // MARK: - The real seams

    /// The router is the one door every reflection goes through, so it is the
    /// one place that has to report.
    func testTheRouterReportsWhateverItShows() {
        let router = ReflectionRouter.shared
        let shows: [(String, () -> Void)] = [
            ("the automation", { router.begin(targetId: UUID()) }),
            ("by hand", { router.begin(targetId: UUID(), surface: Surface.byHand.rawValue) }),
            ("a surface nobody has listed", { router.begin(targetId: UUID(), surface: "something new") }),
            ("incomplete setup", { router.beginIncompleteSetup() }),
            ("the Safari hand-off", { router.beginWeb(targetId: UUID()) }),
        ]
        for (name, show) in shows {
            resetTheApps()
            show()
            XCTAssertFalse(Visit.shared.isTheirOwn, name)
        }

        resetTheApps()
        router.begin(targetId: UUID(), surface: Surface.manual.rawValue)
        XCTAssertTrue(Visit.shared.isTheirOwn, "Write a Reflection")

        router.begin(targetId: UUID())
        XCTAssertFalse(Visit.shared.isTheirOwn, "one that replaces it in place reports as well")
    }

    func testAnyLinkBringsThemIn() throws {
        for link in ["impulsemirror://reflect?target=nonsense", "impulsemirror://", "https://example.com"] {
            resetTheApps()
            DeepLinkRouter.handle(try XCTUnwrap(URL(string: link)))
            Visit.shared.wentToBackground()
            XCTAssertFalse(Visit.shared.isTheirOwn, "\(link), then a lock")
        }
    }

    /// "Open X" and the setup guide's test share this launcher. A test cannot
    /// really leave for another app, so this is the way that fails.
    func testTheLauncherReportsWhoItSendsOn() throws {
        let nobody = try XCTUnwrap(URL(string: "no-app-answers-to-this://"))
        for broughtIn in [false, true] {
            resetTheApps()
            if broughtIn { Visit.shared.cameByLink() }
            let answered = expectation(description: "the launcher answered")
            TargetLauncher.open(nobody) { opened in
                XCTAssertFalse(opened)
                answered.fulfill()
            }
            XCTAssertFalse(Visit.shared.isTheirOwn)
            wait(for: [answered], timeout: 10)
            XCTAssertFalse(Visit.shared.isTheirOwn, "they never left, so the visit has not ended")
            Visit.shared.wentToBackground()
            XCTAssertEqual(Visit.shared.isTheirOwn, !broughtIn, "and neither has what brought them")
        }
    }

    /// The real action. A test host cannot be brought forward for it, so the
    /// request fails here, and that it leaves a mark on the visit it interrupts
    /// is what shows it goes through `whileBroughtForward`. With no app set,
    /// `perform()` takes the incomplete-setup way; the other one is the same call.
    func testTheRealActionGoesPastTheVisit() async throws {
        try onlyWhereTheRequestThrows()
        RetriggerGuard.stampAny(at: .distantPast)
        defer { RetriggerGuard.stampAny(at: .distantPast) }
        XCTAssertTrue(Visit.shared.isTheirOwn)
        _ = try? await ReflectBeforeOpeningIntent().perform()
        XCTAssertFalse(Visit.shared.isTheirOwn)
    }

    /// The same action behind the app they have just opened: whatever brought
    /// them to us before is over. Its own request to come forward fails here,
    /// so no new mark takes the old one's place.
    func testTheRealActionNoticesThatTheyOpenedAnotherApp() async throws {
        try onlyWhereTheRequestThrows()
        let inFront = Visit.shared.inFront
        Visit.shared.inFront = { false }
        defer {
            Visit.shared.inFront = inFront
            RetriggerGuard.stampAny(at: .distantPast)
        }
        Visit.shared.cameByLink()

        RetriggerGuard.stampAny()
        _ = try? await ReflectBeforeOpeningIntent().perform()
        XCTAssertFalse(Visit.shared.isTheirOwn, "inside the window it may be an echo of our own question")

        RetriggerGuard.stampAny(at: .distantPast)
        _ = try? await ReflectBeforeOpeningIntent().perform()
        XCTAssertTrue(Visit.shared.isTheirOwn)
    }

    private func onlyWhereTheRequestThrows() throws {
        let iOS = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        try XCTSkipUnless(iOS == 26, "only tried on iOS 26, where the request throws outside Shortcuts")
    }
}
