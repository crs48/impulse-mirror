import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#endif

/// Drives presentation of the reflection screen from outside the view tree —
/// the App Intents (0001/0031) and the deep-link router call the begin methods,
/// and the root view presents a full-screen cover bound to `pending`.
@MainActor
@Observable
final class ReflectionRouter {
    static let shared = ReflectionRouter()
    private init() {}

    var pending: PendingReflection?

    /// A reflection OWNS the screen (0087, Ananta): whatever else is
    /// presented — a settings sheet, a pause drawer, the wrapped review, a
    /// stale export share — is dismissed first, so the cover always lands on
    /// home. Router-owned covers are dismissed through their routers (their
    /// bindings must reset — a programmatic UIKit dismissal does NOT fire
    /// the delegate that syncs SwiftUI state, which is interactive-only);
    /// anonymous view-local sheets get the UIKit sweep as a fallback, with
    /// the presentation deferred into the dismissal's completion so the
    /// cover never races an in-flight dismissal. Setting `pending` itself
    /// stays an ordinary, ANIMATED presentation (0084): an un-animated
    /// presentation from a view not yet in the window hierarchy is refused
    /// where an animated one is queued and survives — the arrival flash is
    /// `shieldsArrival`'s job, never `animated: false`. Our own cover is NOT
    /// dismissed: when `pending` is already set, assigning the new item
    /// swaps the cover's content in place, and the outgoing reflection
    /// saves its unsaved words on the way out (`QuickReflectionView`'s
    /// onDisappear net).
    private func present(_ next: PendingReflection) {
        #if os(iOS)
        // 0094: first, because the paths below return early, and a reflection
        // that only replaces another one stands in their way just the same.
        Visit.shared.presenting(next.surface)
        #endif
        #if canImport(UIKit)
        guard pending == nil else {
            pending = next
            return
        }
        WrappedReviewRouter.shared.dismiss()
        let root = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
        if let presented = root?.presentedViewController {
            presented.dismiss(animated: false) { [weak self] in
                // Re-checked (0087 review pass 4): a second begin() can land
                // between this dismissal starting and its completion firing,
                // and it takes the direct path below (pending still nil, no
                // presented VC left). Overwriting it here would replace the
                // NEWER reflection with this older one — so the newest
                // caller always wins, and this deferred item yields.
                guard let self, self.pending == nil else { return }
                self.pending = next
            }
            return
        }
        #endif
        pending = next
    }

    /// Per-app: the action knew its app. Which face the screen wears — the
    /// intercept or the session question (0087) — is derived from `surface`,
    /// never passed separately: see `PendingReflection.mode`.
    /// `reachId` (0090) adopts a reach that already exists instead of
    /// minting one: a notification's reach is recorded when it is POSTED,
    /// so a tap-through minutes later is the same open, not a second one.
    func begin(targetId: UUID, startedAt: Date = Date(),
               surface: String = Surface.appIntent.rawValue,
               reachId: UUID? = nil, fromNotification: Bool = false) {
        #if os(iOS)
        // This screen asks about an open, so a notification still waiting to
        // ask about an earlier one is withdrawn (0094).
        if reachId == nil, !MirrorStats.uncounted.contains(surface) {
            OpenReflectNotice.clearPending(targetId: targetId)
        }
        #endif
        present(PendingReflection(kind: .app(targetId), startedAt: startedAt,
                                  surface: surface, reachId: reachId,
                                  fromNotification: fromNotification))
    }

    /// The reflection screen, going up over an app that is opening. The one
    /// thing that starts a cooldown (0094), and one call, so that no seam can
    /// raise the screen and forget to. A tapped notification, a link and a
    /// reflection started in here are none of them that, and use `begin`.
    func beginIntercept(targetId: UUID, surface: String) {
        // Two automations for one app can run side by side, and then both were
        // told to ask before either had armed the window. One open is one reach.
        if let pending, pending.kind == .app(targetId), pending.surface == surface,
           pending.reachId == nil,
           Date().timeIntervalSince(pending.startedAt) < RetriggerGuard.window { return }
        ScreenCooldownState.shared.screenOpened(targetId)
        begin(targetId: targetId, surface: surface)
    }

    /// Per-app action fired with no App selected (0031): incomplete setup — show how
    /// to fix it (no reflection).
    func beginIncompleteSetup(startedAt: Date = Date(), surface: String = "appIntentIncomplete") {
        present(PendingReflection(kind: .incompleteSetup, startedAt: startedAt, surface: surface))
    }

    /// Web target (0033): the user tapped "Reflect in Impulse Mirror" on the
    /// Safari interstitial. `returnURL` is the page they were opening, so
    /// "continue" can hand them back to Safari exactly where they left.
    func beginWeb(targetId: UUID, returnURL: URL? = nil,
                  startedAt: Date = Date(), surface: String = Surface.safariExt.rawValue) {
        present(PendingReflection(kind: .web(targetId, returnURL: returnURL),
                                  startedAt: startedAt, surface: surface))
    }

    /// Whether the root should hold plain paper over its content while this
    /// reflection presents (0087, Ananta): an arrival caused from OUTSIDE the
    /// app — the intent's escalation, a deep link, the Safari hand-off — used
    /// to slide up over live UI, flashing whatever stood beneath (during a
    /// connect test, the very report the reach had just created). The shield
    /// appears with the state change, instantly, so the slide reveals quiet
    /// surface instead. A reflection the user starts by hand keeps its view
    /// of the screen that launched it: that slide answers a tap.
    var shieldsArrival: Bool {
        guard let pending else { return false }
        return !pending.startsInApp
    }

    func clear() { pending = nil }

    /// Closed from outside the question, by the one close button left: the Mac
    /// panel's own (0094). Every way out of a reach arms the window, and this
    /// is one, or switching away and straight back would ask again and count a
    /// second reach.
    func closeFromPanel() {
        if let pending, case .app(let id) = pending.kind,
           !MirrorStats.uncounted.contains(pending.surface) {
            RetriggerGuard.stamp(id)
        }
        clear()
    }
}

/// Which face the reflection screen wears (0087). Not persisted anywhere —
/// provenance is the `surface` string on the Reach; this only shapes the UI.
enum ReflectionMode: String, Equatable {
    /// The intercept: "Why are you reaching for X?", asked before the app.
    case beforeOpening
    /// The session question ("You just left X. What did you notice?"), asked
    /// after the app closed. Noticing-register guided script, no way back
    /// into the app from this screen (they just left it on purpose).
    case afterClosing
}

struct PendingReflection: Identifiable, Equatable {
    enum Kind: Equatable {
        case app(UUID)         // normal per-app reflection
        case incompleteSetup   // per-app action with no App selected (0031)
        case web(UUID, returnURL: URL?)   // Safari-extension interstitial hand-off (0033)
    }

    let id = UUID()
    let kind: Kind
    let startedAt: Date
    let surface: String
    /// An existing `Reach` this reflection's words belong on (0090), rather
    /// than one for `QuickReflectionView` to mint. Non-nil on a notification's
    /// tap-through, where the row was written when the notification went out,
    /// and when "I'm reaching for it" is tapped again during one reach (0094).
    /// Nil everywhere else.
    var reachId: UUID? = nil
    /// They tapped the question on its notification (0094), so the screen
    /// comes up with the answers to it. Said by the tap and never guessed from
    /// `reachId`, which "I'm reaching for it" has too.
    var fromNotification = false

    /// DERIVED from `surface`, never stored (0087 review): the two were one
    /// fact expressed twice, and the incoherent combination — a `closeIntent`
    /// reflection wearing the intercept's "Skip & Open" face — was the easy
    /// mistake. Now it is unrepresentable.
    var mode: ReflectionMode {
        surface == Surface.closeIntent.rawValue ? .afterClosing : .beforeOpening
    }
}
