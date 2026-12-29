#if os(iOS)
import StoreKit
import SwiftData
import SwiftUI

/// Asks for an App Store review, with Apple's own prompt and nothing around it
/// (0094). Not to be confused with the weekly review, which is what every
/// other `Review…` name in this app means.
///
/// The only file that imports StoreKit, and only for `requestReview`: there
/// are no products and no purchases (CLAUDE.md, "There are no payments in the
/// app"). App Review guideline 5.6.1 allows no review prompt of our own, so
/// there is no question before Apple's and no words of ours.
///
/// Apple decides whether it shows: at most three times in 365 days, never in
/// TestFlight, always in a development build. It never tells us which, so the
/// request is the only thing there is to remember.
enum AppStoreReview {

    // MARK: The numbers, all in one place

    /// Enough use: this many counted reaches, on this many different days.
    static let minimumReaches = 30
    static let minimumDays = 7
    /// From one request to the next.
    static let minimumGap: TimeInterval = 120 * 24 * 60 * 60
    /// Not this soon after an app would not open, a mirror was removed or a
    /// pause was set.
    static let badPatch: TimeInterval = 24 * 60 * 60
    /// How long home stays calm before the request, in seconds.
    static let calm: TimeInterval = 1.5

    // MARK: The moment

    /// They are back on home from a page they had opened. It counts the pages
    /// rather than naming them, so a new kind of page needs nothing here.
    static func cameHome(from before: Int, to now: Int) -> Bool { before > 0 && now == 0 }

    /// What has to be true at the moment of asking. No amount of use and no
    /// launch argument gets past any of it.
    struct Moment {
        /// The owner's rule: only in a visit they started (`Visit.isTheirOwn`).
        var visitIsTheirOwn: Bool
        var appIsActive: Bool
        /// Nothing over home: no page, sheet, cover, alert or reflection.
        var homeIsUncovered: Bool
        /// They removed a mirror or paused something in this visit.
        var theyLetGo: Bool

        var isRight: Bool { visitIsTheirOwn && appIsActive && homeIsUncovered && !theyLetGo }
    }

    /// The mirrors they keep and the pauses they have set. Two of these, from
    /// the start of a visit and from now, tell whether they let something go
    /// in between, on whichever screen they did it.
    struct Keeping: Equatable {
        var mirrors: Set<UUID>
        var pausedUntil: Date?
        var mirrorPausedUntil: [UUID: Date]

        /// A mirror is gone, or a pause was set. Adding a mirror, resuming and
        /// a pause running out are not letting go.
        func letGo(since start: Keeping) -> Bool {
            if !start.mirrors.isSubset(of: mirrors) { return true }
            if let pausedUntil, pausedUntil != start.pausedUntil { return true }
            return mirrorPausedUntil.contains { start.mirrorPausedUntil[$0.key] != $0.value }
        }

        @MainActor
        static func now(in ctx: ModelContext) -> Keeping {
            let tracked = FetchDescriptor<Target>(predicate: #Predicate { $0.isTracked })
            let ids = ((try? ctx.fetch(tracked)) ?? []).map(\.id)
            return Keeping(mirrors: Set(ids),
                           pausedUntil: InterceptionPause.until(),
                           mirrorPausedUntil: ids.reduce(into: [:]) { $0[$1] = TargetPause.until($1) })
        }
    }

    // MARK: Enough use

    static func usedEnough(reaches: Int, days: Int) -> Bool {
        reaches >= minimumReaches && days >= minimumDays
    }

    /// Read from the reach log, so somebody who has been here for months
    /// qualifies at once. Newest first and a page at a time, stopping as soon
    /// as the answer is yes: the log can be long.
    @MainActor
    static func usedEnough(in ctx: ModelContext, page: Int = 200,
                           calendar: Calendar = .current) -> Bool {
        var reaches = 0
        var days: Set<Date> = []
        var offset = 0
        while true {
            var d = FetchDescriptor<Reach>(sortBy: [SortDescriptor(\.at, order: .reverse)])
            d.fetchLimit = page
            d.fetchOffset = offset
            let rows = (try? ctx.fetch(d)) ?? []
            let counted = MirrorStats.reaches(rows)
            reaches += counted.count
            days.formUnion(counted.map { calendar.startOfDay(for: $0.at) })
            if usedEnough(reaches: reaches, days: days.count) { return true }
            if rows.count < page { return false }
            offset += page
        }
    }

    // MARK: Not too often

    /// The last request. On this device only, like the cooldown stamps
    /// (CLAUDE.md, sync rules): it says what this phone was asked to show, and
    /// is nothing another device would need to know.
    struct Asked: Equatable {
        var at: Date?
        var version: String?

        private static let atKey = "appStoreReview.askedAt"
        private static let versionKey = "appStoreReview.askedVersion"

        static func last(in defaults: UserDefaults) -> Asked {
            let at = defaults.double(forKey: atKey)
            return Asked(at: at > 0 ? Date(timeIntervalSince1970: at) : nil,
                         version: defaults.string(forKey: versionKey))
        }

        func remember(in defaults: UserDefaults) {
            defaults.set(at?.timeIntervalSince1970, forKey: Self.atKey)
            defaults.set(version, forKey: Self.versionKey)
        }
    }

    /// Never twice for one version, and not before the gap is over. A date in
    /// the future means the clock was moved back since; it is ignored, as in
    /// `StampWindow`, rather than left to block for ever.
    static func mayAskAgain(after last: Asked, version: String, now: Date) -> Bool {
        guard last.version != version else { return false }
        guard let at = last.at, at <= now else { return true }
        return now.timeIntervalSince(at) >= minimumGap
    }

    // MARK: Not when it is going badly

    static func openFailedLately(_ records: [FailureRecord], now: Date) -> Bool {
        records.contains {
            ($0.code == .targetOpenFailed || $0.code == .universalLinkOpenFailed)
                && abs(now.timeIntervalSince($0.at)) < badPatch
        }
    }

    // MARK: Not when they have just let something go

    private static let letGoKey = "appStoreReview.letGoAt"

    /// For the end of a visit in which they removed a mirror or paused
    /// something. A visit can end with the lock button, so `Moment.theyLetGo`
    /// on its own would have forgotten it by the unlock. On this device only,
    /// like `Asked`.
    static func rememberLettingGo(at now: Date = Date(), in defaults: UserDefaults = .standard) {
        defaults.set(now.timeIntervalSince1970, forKey: letGoKey)
    }

    static func letGoLately(in defaults: UserDefaults, now: Date) -> Bool {
        let at = defaults.double(forKey: letGoKey)
        return at > 0 && abs(now.timeIntervalSince1970 - at) < badPatch
    }

    // MARK: Asking

    /// Makes the request if every rule agrees, and remembers it only then.
    /// The cheap rules come first; the log is read last.
    @MainActor
    @discardableResult
    static func ask(at moment: Moment, in ctx: ModelContext, now: Date = Date(),
                    version: String? = nil, defaults: UserDefaults = .standard,
                    failures: [FailureRecord]? = nil, ignoresHistory: Bool? = nil,
                    request: () -> Void) -> Bool {
        guard moment.isRight,
              !openFailedLately(failures ?? FailureLog.shared.records, now: now),
              !letGoLately(in: defaults, now: now)
        else { return false }
        let version = version ?? Bundle.main
            .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        if !(ignoresHistory ?? launchedToPreview) {
            guard mayAskAgain(after: .last(in: defaults), version: version, now: now),
                  usedEnough(in: ctx)
            else { return false }
        }
        Asked(at: now, version: version).remember(in: defaults)
        request()
        return true
    }

    /// `-previewAppStoreReview` (DEBUG) stands in for enough use and for a long
    /// enough gap, so the prompt can be seen in the simulator. It gets past
    /// nothing else: the visit still has to be their own, and after a question
    /// or a link that takes more than opening the app again (`Visit`).
    private static var launchedToPreview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewAppStoreReview")
        #else
        false
        #endif
    }
}

// MARK: - Home's part

extension View {
    /// Lets this screen ask for an App Store review when the person comes back
    /// to it from a page they opened (0094). `pagesOpen` is how many pages are
    /// on its navigation stack.
    func asksForAppStoreReview(pagesOpen: Int) -> some View {
        modifier(AsksForAppStoreReview(pagesOpen: pagesOpen))
    }
}

private struct AsksForAppStoreReview: ViewModifier {
    let pagesOpen: Int

    @Environment(\.requestReview) private var requestReview
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase

    /// What this visit began with, for `Moment.theyLetGo`.
    @State private var atStart: AppStoreReview.Keeping?

    func body(content: Content) -> some View {
        content
            .modifier(CalmReturn(pagesOpen: pagesOpen) {
                AppStoreReview.ask(at: moment, in: ctx) {
                    StandingPrompt.current = StandingPrompt(in: .shared)
                    requestReview()
                }
            })
            .onAppear { atStart = atStart ?? .now(in: ctx) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    if letGoThisVisit == true { AppStoreReview.rememberLettingGo() }
                    atStart = nil
                }
                if phase == .active { atStart = atStart ?? .now(in: ctx) }
            }
    }

    /// Nil while it is not known what the visit began with.
    private var letGoThisVisit: Bool? {
        atStart.map { AppStoreReview.Keeping.now(in: ctx).letGo(since: $0) }
    }

    private var moment: AppStoreReview.Moment {
        AppStoreReview.Moment(
            visitIsTheirOwn: Visit.shared.isTheirOwn,
            appIsActive: UIApplication.shared.applicationState == .active,
            homeIsUncovered: homeIsUncovered,
            theyLetGo: letGoThisVisit ?? true)
    }

    /// Sheets, covers and alerts are all presented by a window's root. An open
    /// menu is not, but it takes a touch to open one, and a touch ends the wait.
    private var homeIsUncovered: Bool {
        ReflectionRouter.shared.pending == nil
            && UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .allSatisfy { $0.rootViewController?.presentedViewController == nil }
    }
}

/// Acts once the person has come back to this screen from a page and then left
/// it alone for a while. Another page, a touch or the app losing its focus ends
/// the wait for good: only coming home again starts a new one.
struct CalmReturn: ViewModifier {
    let pagesOpen: Int
    var calm = AppStoreReview.calm
    let act: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var wait: UUID?

    func body(content: Content) -> some View {
        content
            .background { if wait != nil { TouchWatch { wait = nil } } }
            .onChange(of: pagesOpen) { before, now in
                wait = AppStoreReview.cameHome(from: before, to: now) ? UUID() : nil
            }
            .onChange(of: scenePhase) { wait = nil }
            .task(id: wait) {
                guard let started = wait else { return }
                try? await Task.sleep(for: .seconds(calm))
                guard !Task.isCancelled, wait == started else { return }
                wait = nil
                act()
            }
    }
}

/// Reports a finger coming down anywhere in the window, and stays out of its
/// way: it is asked about each touch and turns every one of them down, so
/// taps, scrolling and long presses never know it is there.
struct TouchWatch: UIViewRepresentable {
    let touched: () -> Void

    func makeUIView(context: Context) -> Anchor { Anchor(touched: touched) }
    func updateUIView(_ view: Anchor, context: Context) {}

    final class Anchor: UIView, UIGestureRecognizerDelegate {
        private let touched: () -> Void
        private let listener = UITapGestureRecognizer()

        init(touched: @escaping () -> Void) {
            self.touched = touched
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            listener.delegate = self
        }

        required init?(coder: NSCoder) { nil }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            listener.view?.removeGestureRecognizer(listener)
            newWindow?.addGestureRecognizer(listener)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldReceive touch: UITouch) -> Bool {
            touched()
            return false
        }
    }
}

/// Takes Apple's prompt down as soon as the app is no longer theirs (0094).
///
/// iOS leaves it up when somebody goes without answering (seen on 26.5). For
/// them that is right: a rating they have begun should not be lost to a lock or
/// a moment in another app. But an automation may be what brings the app
/// forward next, and its question must not open under a request for a rating.
/// StoreKit has no call to take the prompt back, but its window is announced
/// like any other. Should a later iOS show the prompt another way, no such
/// window comes and this does nothing.
@MainActor
final class StandingPrompt {
    /// Kept after the request, because the window can also arrive late.
    static var current: StandingPrompt?

    private let isApples: (UIWindow) -> Bool
    private weak var window: UIWindow?
    private var isOver = false

    init(in visit: Visit, center: NotificationCenter = .default,
         isApples: ((UIWindow) -> Bool)? = nil) {
        // This app has no other use for StoreKit, so any window of its is this one.
        self.isApples = isApples ?? { Bundle(for: type(of: $0)) == Bundle(for: SKOverlay.self) }
        NotificationCenter.default.addObserver(self, selector: #selector(windowAppeared),
                                               name: UIWindow.didBecomeVisibleNotification, object: nil)
        center.addObserver(self, selector: #selector(theyLeft),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(theyAreBack),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
        visit.onceNoLongerTheirs { [weak self] in
            self?.isOver = true
            self?.takeDown()
        }
    }

    @objc private func windowAppeared(_ note: Notification) {
        guard let appeared = note.object as? UIWindow, isApples(appeared) else { return }
        window = appeared
        if isOver { takeDown() }
    }

    /// Out of sight while they are away. iOS photographs the app as it goes and
    /// shows that picture first when it comes forward again, whoever brings it.
    /// Transparent rather than hidden, so StoreKit has nothing to react to.
    @objc private func theyLeft() { window?.alpha = 0 }
    @objc private func theyAreBack() { window?.alpha = 1 }

    private func takeDown() {
        window?.rootViewController?.presentedViewController?.dismiss(animated: false)
        window?.isHidden = true
    }
}
#endif
