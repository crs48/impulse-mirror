#if os(iOS)
import UIKit

/// Presents UI only once the app is genuinely active (0087). A notification
/// tap delivers its response while the app is still activating, and a
/// `fullScreenCover` presented in that window wedges: the dimming layer
/// lands, the content never mounts, the screen freezes. Activation EVENTS
/// proved racy in both directions on device, so this polls UIKit's
/// `applicationState`, then waits one settle beat, then re-verifies before
/// presenting. One owner for the whole dance; the close question's tap and
/// the review's tap both route through it.
///
/// Bounds are WALL-CLOCK deadlines, not attempt counts (0087 review): a
/// suspended `asyncAfter` timer fires whenever the process next runs, which
/// can be hours after the tap — an attempt counter would happily present a
/// stale screen then. Past `waitBudget` without ever seeing `.active`, or
/// past `staleBudget` in total, the presenter GIVES UP through `onGiveUp`,
/// so no tap is ever silently eaten: callers decide whether giving up means
/// recording an abandonment (the close tap) or falling back to state-driven
/// routing (the review tap).
@MainActor
enum ScenePresenter {
    /// How long to wait for the scene to first become active.
    static let waitBudget: TimeInterval = 8
    /// The absolute ceiling: past this, presenting would be about a moment
    /// the user no longer remembers (the suspended-timer case).
    static let staleBudget: TimeInterval = 60

    static func whenActive(since start: Date = Date(),
                           everActive: Bool = false,
                           onGiveUp: (@MainActor () -> Void)? = nil,
                           _ present: @escaping @MainActor () -> Void) {
        let elapsed = Date().timeIntervalSince(start)
        guard elapsed < staleBudget else { onGiveUp?(); return }
        if UIApplication.shared.applicationState == .active {
            // One settle beat AFTER activation: UIKit reporting `.active`
            // and the scene being safe to present over are not quite the
            // same instant. The beat re-verifies — the user can background
            // again inside it — and re-enters the wait rather than
            // presenting into a backgrounded scene.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard Date().timeIntervalSince(start) < staleBudget else {
                    onGiveUp?()
                    return
                }
                if UIApplication.shared.applicationState == .active {
                    present()
                } else {
                    whenActive(since: start, everActive: true,
                               onGiveUp: onGiveUp, present)
                }
            }
        } else if elapsed < waitBudget || everActive {
            // `everActive` is the latch (0087 review pass 4): `waitBudget`
            // bounds the wait for the scene to FIRST become active, per its
            // own doc — once it has been seen active, a transient
            // de-activation (notification shade, incoming call) near the
            // 8s mark must not trigger an instant give-up while most of
            // `staleBudget` remains. Past the first activation, only the
            // stale ceiling ends the wait.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                whenActive(since: start, everActive: everActive,
                           onGiveUp: onGiveUp, present)
            }
        } else {
            onGiveUp?()
        }
    }
}
#endif
