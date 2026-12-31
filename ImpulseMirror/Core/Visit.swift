#if os(iOS)
import UIKit

/// Did the person come here because they wanted to? (0094)
///
/// `AppStoreReview` reads this, because nobody is asked for a review unless
/// they opened the app themselves. Two things say that they did not:
///
/// - **They were brought in**, by an automation, a notification of ours or a
///   link. This outlives the background, because a background may be nothing
///   more than the lock button: unlocking puts us back in front although
///   nobody opened anything, and iOS does not say which of the two it was. It
///   ends once they are known to have gone somewhere else, because from then
///   on only they can have come back.
/// - **We stepped in between** them and something else, with a question or a
///   hand-off, in a visit that was their own. This ends with the visit, which
///   runs from the app coming to the front until the next background. Control
///   Center or a permission alert passes through `.inactive` and ends nothing.
///
/// **Anything new that brings the app forward has to say so here.** A visit
/// counts as their own until something tells this type otherwise.
@MainActor
final class Visit {
    static let shared = Visit()

    var isTheirOwn: Bool { !broughtIn && !spoiled && arriving == 0 }

    /// Stored, because iOS may end the app while the phone is locked and start
    /// it again, in front, when it is unlocked: a fresh start proves nothing
    /// either. On this device only, like the cooldown stamps, because it says
    /// how this phone came to show the app (CLAUDE.md, sync rules).
    private var broughtIn: Bool {
        get { defaults.bool(forKey: Self.broughtInKey) }
        set {
            defaults.set(newValue, forKey: Self.broughtInKey)
            if newValue { noLongerTheirs() }
        }
    }
    static let broughtInKey = "visit.broughtIn"

    private var spoiled = false { didSet { if spoiled { noLongerTheirs() } } }

    /// Automations bringing the app forward at this moment. Counted rather than
    /// marked, because a request can fail and two can be under way.
    private var arriving = 0

    /// Not private, so that a test can put the app behind another one.
    var inFront: @MainActor () -> Bool
    private let standingSurface: @MainActor () -> String?
    private let defaults: UserDefaults

    /// UIKit's notifications, not SwiftUI's `scenePhase`, which arrives with a
    /// view update: a late `.background` could wipe what the next visit has
    /// already been told.
    init(center: NotificationCenter = .default, defaults: UserDefaults = .standard,
         inFront: (@MainActor () -> Bool)? = nil,
         standingSurface: (@MainActor () -> String?)? = nil) {
        self.defaults = defaults
        self.inFront = inFront ?? { UIApplication.shared.applicationState != .background }
        self.standingSurface = standingSurface ?? { ReflectionRouter.shared.pending?.surface }
        center.addObserver(self, selector: #selector(wentToBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(cameToFront),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    // MARK: They were brought in

    /// A link opened us.
    func cameByLink() { broughtIn = true }

    /// They answered a notification of ours. A reply typed into it opens
    /// nothing, so on its own it says nothing about the next visit.
    func answeredNotification(opensApp: Bool) {
        if opensApp { broughtIn = true } else if inFront() { spoiled = true }
    }

    /// Wraps the request that brings us forward for an automation. The visit is
    /// off limits from before the request until the answer, which covers the
    /// moment between arriving and the question appearing.
    ///
    /// A request that fails leaves no mark, because nothing came forward. The
    /// exception is an app that is in front anyway: they were with us when the
    /// automation cut in, and that visit is no longer only theirs.
    nonisolated func whileBroughtForward(_ escalate: () async throws -> Void) async rethrows {
        await arrivalBegan()
        do {
            try await escalate()
        } catch {
            await arrivalEnded(cameForward: false)
            throw error
        }
        await arrivalEnded(cameForward: true)
    }

    private func arrivalBegan() {
        arriving += 1
        noLongerTheirs()
    }

    private func arrivalEnded(cameForward: Bool) {
        arriving -= 1
        if cameForward { broughtIn = true } else if inFront() { spoiled = true }
    }

    // MARK: They have gone somewhere else since

    /// We are sending them on to another app: this visit is no longer only
    /// theirs, and the next one starts clean. Wraps the launcher's answer,
    /// because if that app will not open they are still here, and so is
    /// whatever brought them.
    func sendingOn(then answer: @escaping (Bool) -> Void) -> (Bool) -> Void {
        let before = broughtIn
        spoiled = true
        broughtIn = false
        return { [self] opened in
            if !opened, before { broughtIn = true }
            answer(opened)
        }
    }

    /// An automation ran because they opened an app, and we were behind it.
    func anotherAppOpened() {
        if !inFront() { broughtIn = false }
    }

    // MARK: We stepped in between

    /// A reflection is about to show. Only "Write a Reflection" leaves the
    /// visit theirs. Written as the one surface that is allowed, so that a new
    /// one spoils the visit unless somebody decides otherwise.
    func presenting(_ surface: String) {
        if surface != Surface.manual.rawValue { spoiled = true }
    }

    @objc func wentToBackground() { spoiled = false }

    /// A question that was still up when they left is what they come back to,
    /// so the new visit starts in front of it too.
    @objc private func cameToFront() {
        if let surface = standingSurface() { presenting(surface) }
    }

    // MARK: What only belongs in a visit of their own

    private var endings: [@MainActor () -> Void] = []

    /// Runs `act` once, as soon as the app is no longer theirs. For something
    /// shown only because it is (`StandingPrompt`). Leaving is not that yet:
    /// somebody who locks the phone comes back to what they left.
    func onceNoLongerTheirs(_ act: @escaping @MainActor () -> Void) {
        if isTheirOwn { endings.append(act) } else { act() }
    }

    private func noLongerTheirs() {
        let acts = endings
        endings = []
        acts.forEach { $0() }
    }
}
#endif
