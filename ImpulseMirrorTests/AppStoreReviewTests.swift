import XCTest
import SwiftData
import SwiftUI
@testable import ImpulseMirror

/// When an App Store review may be asked for (0094), rule by rule, and what is
/// remembered afterwards. Whose visit it is has its own suite (`VisitTests`);
/// here it is one value among the others, and the one nothing gets past.
@MainActor
final class AppStoreReviewTests: XCTestCase {

    private let day: TimeInterval = 24 * 60 * 60
    private let now = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
        .addingTimeInterval(12 * 60 * 60)
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var requests = 0

    override func setUp() {
        super.setUp()
        suiteName = "app.store.review.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        requests = 0
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        InterceptionPause.resume()
        super.tearDown()
    }

    // MARK: - Fixtures

    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// `reaches` rows dealt out over the last `days` days, a minute apart.
    private func log(_ reaches: Int, over days: Int, surface: Surface = .appIntent,
                     startingAt offset: Int = 0, in ctx: ModelContext) {
        for i in 0..<reaches {
            let midday = Calendar.current.date(byAdding: .day, value: -(offset + i % days), to: now)!
            ctx.insert(Reach(at: midday.addingTimeInterval(-Double(i) * 60),
                             surface: surface.rawValue, intercepted: true))
        }
        try! ctx.save()
    }

    private func enoughUse() -> ModelContext {
        let ctx = makeContext()
        log(30, over: 7, in: ctx)
        return ctx
    }

    private let right = AppStoreReview.Moment(visitIsTheirOwn: true, appIsActive: true,
                                              homeIsUncovered: true, theyLetGo: false)

    private func ask(at moment: AppStoreReview.Moment? = nil, in ctx: ModelContext? = nil,
                     now: Date? = nil, version: String = "2.0", failures: [FailureRecord] = [],
                     ignoresHistory: Bool = false) -> Bool {
        AppStoreReview.ask(at: moment ?? right, in: ctx ?? enoughUse(), now: now ?? self.now,
                           version: version, defaults: defaults, failures: failures,
                           ignoresHistory: ignoresHistory) { requests += 1 }
    }

    private var remembered: AppStoreReview.Asked { .last(in: defaults) }
    private let nothing = AppStoreReview.Asked(at: nil, version: nil)

    // MARK: - Asking

    func testAsksOnceAndRemembersItWhenEveryRuleAgrees() {
        XCTAssertTrue(ask())
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(remembered, .init(at: now, version: "2.0"))

        XCTAssertFalse(ask(now: now.addingTimeInterval(60)))
        XCTAssertEqual(requests, 1)
    }

    func testAnyOnePartOfTheMomentIsEnoughToRefuse() {
        let wrong: [(String, (inout AppStoreReview.Moment) -> Void)] = [
            ("a visit they did not start", { $0.visitIsTheirOwn = false }),
            ("not active", { $0.appIsActive = false }),
            ("something over home", { $0.homeIsUncovered = false }),
            ("removed a mirror or paused", { $0.theyLetGo = true }),
        ]
        for (name, spoil) in wrong {
            var moment = right
            spoil(&moment)
            XCTAssertFalse(ask(at: moment), name)
            // The launch argument stands in for the history, never for this.
            XCTAssertFalse(ask(at: moment, ignoresHistory: true), name)
        }
        XCTAssertEqual(requests, 0)
        XCTAssertEqual(remembered, nothing, "no request, nothing to remember")
    }

    func testNothingIsRememberedWhenAnyRuleRefuses() {
        let few = makeContext()
        log(29, over: 7, in: few)
        XCTAssertFalse(ask(in: few))
        XCTAssertFalse(ask(failures: [failure(.targetOpenFailed, ago: 60)]))
        XCTAssertEqual(remembered, nothing)

        let before = AppStoreReview.Asked(at: now.addingTimeInterval(-10 * day), version: "1.0")
        before.remember(in: defaults)
        XCTAssertFalse(ask())
        XCTAssertEqual(remembered, before, "refusing must not start the wait over")
        XCTAssertEqual(requests, 0)
    }

    func testThePreviewArgumentStandsInForTheHistoryOnly() {
        AppStoreReview.Asked(at: now, version: "2.0").remember(in: defaults)
        let empty = makeContext()
        XCTAssertFalse(ask(in: empty))
        XCTAssertTrue(ask(in: empty, ignoresHistory: true))
        XCTAssertFalse(ask(in: empty, failures: [failure(.targetOpenFailed, ago: 60)],
                           ignoresHistory: true))
        XCTAssertEqual(requests, 1)
    }

    // MARK: - The moment

    func testComingHomeMeansTheLastPageClosed() {
        XCTAssertTrue(AppStoreReview.cameHome(from: 1, to: 0))
        XCTAssertTrue(AppStoreReview.cameHome(from: 3, to: 0), "all the way back at once")
        XCTAssertFalse(AppStoreReview.cameHome(from: 0, to: 0), "a launch")
        XCTAssertFalse(AppStoreReview.cameHome(from: 0, to: 1), "on their way out")
        XCTAssertFalse(AppStoreReview.cameHome(from: 2, to: 1), "back, but not home")
    }

    func testRemovingAMirrorOrPausingIsLettingGo() {
        let a = UUID(), b = UUID()
        let start = AppStoreReview.Keeping(mirrors: [a, b], pausedUntil: nil,
                                           mirrorPausedUntil: [b: now])
        func letGo(_ change: (inout AppStoreReview.Keeping) -> Void) -> Bool {
            var later = start
            change(&later)
            return later.letGo(since: start)
        }
        XCTAssertTrue(letGo { $0.mirrors.remove(a) })
        XCTAssertTrue(letGo { $0.pausedUntil = now })
        XCTAssertTrue(letGo { $0.mirrorPausedUntil[a] = now })
        XCTAssertTrue(letGo { $0.mirrorPausedUntil[b] = now.addingTimeInterval(day) }, "for longer")

        XCTAssertFalse(letGo { _ in })
        XCTAssertFalse(letGo { $0.mirrors.insert(UUID()) }, "adding one")
        XCTAssertFalse(letGo { $0.mirrorPausedUntil[b] = nil }, "resuming, or a pause running out")
    }

    func testLettingGoIsReadFromTheRealStores() throws {
        let ctx = makeContext()
        let kept = Target(displayName: "Kept", urlScheme: "kept")
        let removed = Target(displayName: "Removed", urlScheme: "removed")
        ctx.insert(kept)
        ctx.insert(removed)
        try ctx.save()
        defer { TargetPause.forget(kept.id) }
        let start = AppStoreReview.Keeping.now(in: ctx)
        XCTAssertEqual(start.mirrors, [kept.id, removed.id])
        XCTAssertFalse(AppStoreReview.Keeping.now(in: ctx).letGo(since: start))

        TargetPause.pause(kept.id, until: .distantFuture)
        XCTAssertTrue(AppStoreReview.Keeping.now(in: ctx).letGo(since: start))
        TargetPause.resume(kept.id)
        XCTAssertFalse(AppStoreReview.Keeping.now(in: ctx).letGo(since: start))

        InterceptionPause.pause(until: .distantFuture)
        XCTAssertTrue(AppStoreReview.Keeping.now(in: ctx).letGo(since: start))
        InterceptionPause.resume()

        removed.isTracked = false
        XCTAssertTrue(AppStoreReview.Keeping.now(in: ctx).letGo(since: start),
                      "seen before it is saved, because home is back that soon")
    }

    // MARK: - Enough use

    func testEnoughUseAtBelowAndAboveItsEdges() {
        XCTAssertEqual(AppStoreReview.minimumReaches, 30)
        XCTAssertEqual(AppStoreReview.minimumDays, 7)
        XCTAssertFalse(AppStoreReview.usedEnough(reaches: 29, days: 7))
        XCTAssertTrue(AppStoreReview.usedEnough(reaches: 30, days: 7))
        XCTAssertTrue(AppStoreReview.usedEnough(reaches: 31, days: 7))
        XCTAssertFalse(AppStoreReview.usedEnough(reaches: 30, days: 6))
        XCTAssertTrue(AppStoreReview.usedEnough(reaches: 30, days: 8))
        XCTAssertFalse(AppStoreReview.usedEnough(reaches: 500, days: 6), "one busy week is not a habit")
    }

    func testTheLogIsReadThroughTheCountingRule() {
        let short = makeContext()
        log(29, over: 7, in: short)
        // Journaling and session notes are not reaches (`MirrorStats.uncounted`).
        log(20, over: 20, surface: .manual, in: short)
        log(20, over: 20, surface: .closeIntent, in: short)
        XCTAssertFalse(ask(in: short))
        log(1, over: 1, in: short)
        XCTAssertTrue(ask(in: short), "the thirtieth")

        let sixDays = makeContext()
        log(200, over: 6, in: sixDays)
        XCTAssertFalse(AppStoreReview.usedEnough(in: sixDays))
        log(1, over: 1, startingAt: 6, in: sixDays)
        XCTAssertTrue(AppStoreReview.usedEnough(in: sixDays), "the seventh day")
    }

    /// The same answer whichever way the pages fall.
    func testReadingTheLogInPagesChangesNothing() {
        let enough = enoughUse()
        let short = makeContext()
        log(30, over: 6, in: short)
        for page in [1, 7, 10, 29, 30, 31, 200] {
            XCTAssertTrue(AppStoreReview.usedEnough(in: enough, page: page), "\(page)")
            XCTAssertFalse(AppStoreReview.usedEnough(in: short, page: page), "\(page)")
        }
        XCTAssertFalse(AppStoreReview.usedEnough(in: makeContext()), "an empty log")
    }

    // MARK: - Not too often

    func testTheGapAtBelowAndAboveItsEdge() {
        XCTAssertEqual(AppStoreReview.minimumGap, 120 * day)
        func mayAsk(after gap: TimeInterval) -> Bool {
            AppStoreReview.mayAskAgain(after: .init(at: now.addingTimeInterval(-gap), version: "1.0"),
                                       version: "2.0", now: now)
        }
        XCTAssertFalse(mayAsk(after: 0))
        XCTAssertFalse(mayAsk(after: 120 * day - 1))
        XCTAssertTrue(mayAsk(after: 120 * day))
        XCTAssertTrue(mayAsk(after: 120 * day + 1))
        XCTAssertTrue(AppStoreReview.mayAskAgain(after: nothing, version: "2.0", now: now),
                      "never asked")
    }

    func testNeverTwiceForTheSameVersion() {
        AppStoreReview.Asked(at: now.addingTimeInterval(-500 * day), version: "2.0").remember(in: defaults)
        XCTAssertFalse(ask(version: "2.0"))
        XCTAssertTrue(ask(version: "2.0.1"))
    }

    /// A remembered date in the future says nothing about how long ago we
    /// asked, so it must not block for ever. The version still counts.
    func testAClockMovedBackDoesNotBlockForEver() {
        AppStoreReview.Asked(at: now.addingTimeInterval(400 * day), version: "1.0").remember(in: defaults)
        XCTAssertFalse(ask(version: "1.0"))
        XCTAssertTrue(ask(version: "2.0"))
        XCTAssertEqual(remembered.at, now, "and the bad date is gone")
    }

    // MARK: - Not when it is going badly

    private func failure(_ code: FailureCode, ago: TimeInterval) -> FailureRecord {
        FailureRecord(at: now.addingTimeInterval(-ago), code: code, detail: nil, version: "2.0")
    }

    func testAnAppThatWouldNotOpenBlocksItForADay() {
        XCTAssertFalse(ask(failures: [failure(.targetOpenFailed, ago: 1)]))
        XCTAssertFalse(ask(failures: [failure(.universalLinkOpenFailed, ago: 1)]))
        XCTAssertFalse(ask(failures: [failure(.targetOpenFailed, ago: day - 1)]))
        XCTAssertTrue(ask(failures: [failure(.targetOpenFailed, ago: day)]))
    }

    func testOnlyThatKindOfFailureBlocksIt() {
        let others = FailureCode.allCases.filter { ![.targetOpenFailed, .universalLinkOpenFailed].contains($0) }
        XCTAssertTrue(ask(failures: others.map { failure($0, ago: 1) }))
    }

    func testAFailureFromBeforeTheClockMovedBack() {
        XCTAssertFalse(ask(failures: [failure(.targetOpenFailed, ago: -60)]), "still just now")
        XCTAssertTrue(ask(failures: [failure(.targetOpenFailed, ago: -30 * day)]))
    }

    // MARK: - Not when they have just let something go

    /// The launch argument is on throughout, and does not get past it.
    func testLettingSomethingGoBlocksItForADay() {
        func asks(after ago: TimeInterval) -> Bool {
            AppStoreReview.rememberLettingGo(at: now.addingTimeInterval(-ago), in: defaults)
            return ask(ignoresHistory: true)
        }
        XCTAssertTrue(ask(ignoresHistory: true), "never")
        XCTAssertFalse(asks(after: 0))
        XCTAssertFalse(asks(after: 30), "a lock and an unlock later")
        XCTAssertFalse(asks(after: day - 1))
        XCTAssertTrue(asks(after: day))
        XCTAssertFalse(asks(after: -60), "the clock moved back a little: still just now")
        XCTAssertTrue(asks(after: -30 * day), "a long way back must not block for ever")
    }

    /// The real ledger, not a hand-made list.
    func testTheLedgersOwnRecordsAreTheOnesRead() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let ledger = FailureLog(directory: dir)
        ledger.record(.targetOpenFailed)
        XCTAssertFalse(ask(now: Date(), failures: ledger.records))
    }
}

@MainActor
private extension XCTestCase {
    func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// Looks again and again rather than after a fixed time, because a busy
    /// machine renders late and that is not what is being tested.
    func eventually(_ done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(20)
        while !done(), Date() < deadline { spin(0.02) }
        return done()
    }
}

/// Home remembers it when they let something go and leave (0094), on a real
/// view, because leaving may be no more than the lock button.
@MainActor
final class LettingGoTests: XCTestCase {

    @MainActor
    private final class Phone: ObservableObject {
        @Published var phase = ScenePhase.active
        var seen: ScenePhase?
    }

    private struct Home: View {
        @ObservedObject var phone: Phone
        let ctx: ModelContext
        var body: some View {
            Color.clear
                .asksForAppStoreReview(pagesOpen: 0)
                .environment(\.scenePhase, phone.phase)
                .modelContext(ctx)
                .onAppear { phone.seen = phone.phase }
                .onChange(of: phone.phase) { _, phase in phone.seen = phase }
        }
    }

    private let key = "appStoreReview.letGoAt"
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        InterceptionPause.resume()
        UserDefaults.standard.removeObject(forKey: key)
        super.tearDown()
    }

    func testLeavingAfterLettingGoIsRemembered() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        InterceptionPause.resume()
        UserDefaults.standard.removeObject(forKey: key)

        let phone = Phone()
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first))
        self.window = window
        window.rootViewController = UIHostingController(
            rootView: Home(phone: phone, ctx: ModelContext(container)))
        window.isHidden = false
        XCTAssertTrue(eventually { phone.seen == .active })

        func goTo(_ phase: ScenePhase) {
            phone.phase = phase
            XCTAssertTrue(eventually { phone.seen == phase })
            spin(0.1)
        }
        func isRemembered() -> Bool { AppStoreReview.letGoLately(in: .standard, now: Date()) }

        goTo(.background)
        XCTAssertFalse(isRemembered(), "there is nothing to remember")
        goTo(.active)

        InterceptionPause.pause(until: .distantFuture)
        InterceptionPause.resume()
        goTo(.background)
        XCTAssertFalse(isRemembered(), "undone before they left")
        goTo(.active)

        InterceptionPause.pause(until: .distantFuture)
        goTo(.inactive)
        XCTAssertFalse(isRemembered(), "Control Center: the visit goes on")
        goTo(.background)
        XCTAssertTrue(isRemembered())
    }
}

/// The wait between coming home and asking (0094), on a real view in a real
/// window. Whatever interrupts it ends it, and nothing is kept for later.
@MainActor
final class CalmReturnTests: XCTestCase {

    @MainActor
    private final class Phone: ObservableObject {
        @Published var pages: Int
        @Published var phase = ScenePhase.active
        var appeared = false
        var asked = 0
        let window: UIWindow
        static let calm = 2.0

        init(in scene: UIWindowScene, pages: Int) {
            self.pages = pages
            window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: Home(phone: self))
            window.isHidden = false
        }

        /// In place for exactly as long as a wait is on.
        var watch: UIGestureRecognizer? {
            window.gestureRecognizers?.first { $0.delegate is TouchWatch.Anchor }
        }
    }

    private struct Home: View {
        @ObservedObject var phone: Phone
        var body: some View {
            Color.clear
                .modifier(CalmReturn(pagesOpen: phone.pages, calm: Phone.calm) { phone.asked += 1 })
                .environment(\.scenePhase, phone.phase)
                .onAppear { phone.appeared = true }
        }
    }

    private var phones: [Phone] = []

    override func tearDown() {
        phones.forEach { $0.window.isHidden = true; $0.window.rootViewController = nil }
        phones = []
        super.tearDown()
    }

    private func phone(pages: Int) throws -> Phone {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first)
        let phone = Phone(in: scene, pages: pages)
        phones.append(phone)
        return phone
    }

    /// Side by side, so that the one left alone shows how long the others had.
    func testOnlyAHomeThatIsLeftAloneAsks() throws {
        let launched = try phone(pages: 0)
        let alone = try phone(pages: 1)
        let anotherPage = try phone(pages: 1), focus = try phone(pages: 1), touched = try phone(pages: 1)
        XCTAssertTrue(eventually { phones.allSatisfy { $0.appeared } })

        // A machine that stands still for as long as the wait itself, as a busy
        // one can, says nothing about what ends a wait.
        let began = Date()
        func stoodStill() -> Bool { Date().timeIntervalSince(began) >= Phone.calm }

        [alone, anotherPage, focus, touched].forEach { $0.pages = 0 }
        let allWait = eventually { stoodStill() || phones.allSatisfy { $0 === launched || $0.watch != nil } }
        try XCTSkipIf(stoodStill(), "the wait was over before it could be interrupted")
        XCTAssertTrue(allWait, "coming home starts the wait")
        XCTAssertNil(launched.watch, "a launch does not")

        anotherPage.pages = 1
        focus.phase = .inactive
        let watch = try XCTUnwrap(touched.watch)
        XCTAssertEqual(watch.delegate?.gestureRecognizer?(watch, shouldReceive: UITouch()), false,
                       "it sees the touch and leaves it to whoever it was for")
        let allEnded = eventually { stoodStill() || phones.allSatisfy { $0 === alone || $0.watch == nil } }
        try XCTSkipIf(stoodStill(), "the wait was over before it could be interrupted")
        XCTAssertTrue(allEnded, "each of them ends the wait")
        focus.phase = .active

        XCTAssertTrue(eventually { alone.asked > 0 })
        spin(1)
        XCTAssertEqual(alone.asked, 1, "once")
        XCTAssertEqual(launched.asked, 0)
        XCTAssertEqual(anotherPage.asked, 0)
        XCTAssertEqual(focus.asked, 0, "having the focus back does not bring the wait back")
        XCTAssertEqual(touched.asked, 0)

        // Dropped is not forbidden: coming home again is a new chance.
        anotherPage.pages = 0
        XCTAssertTrue(eventually { anotherPage.asked > 0 })
    }
}

/// Apple's prompt waits for them and is never there for an automation (0094).
/// The windows are stand-ins, because the real one only comes when iOS decides
/// to show it.
@MainActor
final class StandingPromptTests: XCTestCase {

    private final class ApplesWindow: UIWindow {}

    private let center = NotificationCenter()
    private let suiteName = "standing.prompt.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private lazy var visit = Visit(center: center, defaults: defaults,
                                   inFront: { true }, standingSurface: { nil })
    private var standing: StandingPrompt?
    private var windows: [UIWindow] = []

    override func tearDown() {
        // XCTest keeps this object, and one that is over takes down every
        // window like it that comes later. The app keeps only the newest.
        standing = nil
        windows.forEach { $0.isHidden = true }
        windows = []
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func ask() {
        standing = StandingPrompt(in: visit, center: center) { $0 is ApplesWindow }
    }

    private func leave() {
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    private func comeBack() {
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Shown the way StoreKit does it: a window of its own, with the prompt
    /// presented inside it.
    private func appear<W: UIWindow>(_ make: (UIWindowScene) -> W) throws -> W {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first)
        let window = make(scene)
        windows.append(window)
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.present(UIViewController(), animated: false)
        return window
    }

    /// A lock, or a moment in another app, with the stars already chosen.
    func testItIsStillThereWhenTheyComeBack() throws {
        ask()
        let prompt = try appear(ApplesWindow.init(windowScene:))
        let other = try appear(UIWindow.init(windowScene:))
        let stars = try XCTUnwrap(prompt.rootViewController?.presentedViewController)
        for _ in 1...2 {
            leave()
            XCTAssertEqual(prompt.alpha, 0, "out of sight before iOS photographs the app")
            XCTAssertFalse(prompt.isHidden, "and StoreKit has nothing to react to")
            XCTAssertEqual(other.alpha, 1, "nobody else's window is touched")
            comeBack()
            XCTAssertEqual(prompt.alpha, 1)
            XCTAssertTrue(prompt.rootViewController?.presentedViewController === stars, "as they left it")
        }
    }

    func testItIsGoneBeforeAnAutomationBringsTheAppForward() async throws {
        ask()
        let prompt = try appear(ApplesWindow.init(windowScene:))
        leave()
        await visit.whileBroughtForward {
            XCTAssertTrue(prompt.isHidden)
            comeBack()
        }
        XCTAssertTrue(prompt.isHidden, "coming forward does not bring it back")
    }

    func testItGoesAtOnceWhenAQuestionCutsIn() throws {
        ask()
        let prompt = try appear(ApplesWindow.init(windowScene:))
        visit.presenting("appIntent")
        XCTAssertTrue(prompt.isHidden)
    }

    /// Asked for in time, but slow to come: by now a question has cut in.
    func testOneThatComesTooLateIsNotLeftUp() throws {
        ask()
        visit.presenting("appIntent")
        XCTAssertTrue(try appear(ApplesWindow.init(windowScene:)).isHidden)
    }

    func testANewRequestIsNotHeldBackByTheLastOne() throws {
        ask()
        visit.presenting("appIntent")
        leave()
        comeBack()
        ask()
        XCTAssertFalse(try appear(ApplesWindow.init(windowScene:)).isHidden)
    }

    /// With the app's own idea of which window is Apple's.
    func testAWindowOfOursIsNeverTakenForApples() throws {
        standing = StandingPrompt(in: visit, center: center)
        let ours = [try appear(UIWindow.init(windowScene:)), try appear(ApplesWindow.init(windowScene:))]
        visit.presenting("appIntent")
        XCTAssertTrue(ours.allSatisfy { !$0.isHidden })
    }
}
