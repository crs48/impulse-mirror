import Foundation
import SwiftData

/// Records the silent branches of the gate (0045, slimmed 0054). Every automation
/// fire is a real event; only one of the silent ones still mints a row:
///
/// - **`.cooldown`** — the app opened inside the window a prior reach left. The same
///   reach; nothing new to record ("did it open" is not a metric we track — 0054).
/// - **`.paused`** — the app opened while globally paused, no interception: a new
///   `Reach` with `intercepted == false`.
/// - **`.afterMode`** — the reflection moved to the session's far side (0078):
///   the same silent row as `.paused`, PLUS the cooldown stamp an interception
///   would have left, so a burst of re-opens stays one reach and the row can
///   anchor the close side's session measurement.
enum SilentOpen {
    @MainActor
    static func record(_ reason: InterceptionGate.Reason, targetId: UUID, surface: String) {
        // 0059 — a `SelfOpen` guard sat here, swallowing the one automation fire that
        // the custom-app form's "Test return" button provoked. That button was the
        // only thing in the app that ever launched another app on purpose, so with it
        // gone the guard had no producer and went with it.
        switch reason {
        case .cooldown:
            return
        case .paused, .afterMode:
            let ctx = AppDatabase.shared.context
            let reach = Reach(target: TargetStore.shared.target(id: targetId),
                              at: Date(), surface: surface,
                              intercepted: false)
            ctx.insert(reach)
            try? ctx.save()
            // The pause branch deliberately does NOT arm the window (0054 —
            // a run of paused opens records a reach each). After-mode is the
            // opposite call on purpose: with no screen and no question in the
            // way, the window is the ONLY thing keeping a burst of re-opens
            // one reach, which is what a reach is (0045).
            if reason == .afterMode { RetriggerGuard.stamp(targetId) }
        }
    }
}
