import Foundation
import SwiftData

/// Records the silent branches of the gate (0045, slimmed 0054). Every automation
/// fire is a real event; only one of the silent ones still mints a row:
///
/// - **`.cooldown`** — the app opened inside the window a prior reach left. The same
///   reach; nothing new to record ("did it open" is not a metric we track — 0054).
/// - **`.paused`** — the app opened while globally paused, no interception: a new
///   `Reach` with `intercepted == false`.
/// - **`.countingOnly` (0088)** — the mirror's style is Silent, or it is
///   Minimal on a device that has not allowed notifications. Same row as a
///   paused fire: a reach with no surface. What differs is upstream, in the
///   gate, where this branch arms the cooldown and the paused one does not.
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
        case .paused, .countingOnly:
            let ctx = AppDatabase.shared.context
            let reach = Reach(target: TargetStore.shared.target(id: targetId),
                              at: Date(), surface: surface,
                              intercepted: false)
            ctx.insert(reach)
            try? ctx.save()
        }
    }

    /// The notify path's row (0088): minted BEFORE the notification is
    /// posted, so counting never depends on an answer, and returned so its id
    /// can ride in the notification's `userInfo` — an inline reply and a
    /// tap-through both write their words onto this row rather than minting a
    /// second one for the same open.
    ///
    /// `intercepted: true` on purpose: a surface DID appear. The notification
    /// is the reflection surface here, exactly as `CloseReflectNotice` treats
    /// its own (0087).
    @MainActor
    @discardableResult
    static func recordAsked(targetId: UUID, surface: String) -> UUID? {
        let ctx = AppDatabase.shared.context
        guard let target = TargetStore.shared.target(id: targetId) else { return nil }
        let reach = Reach(target: target, at: Date(), surface: surface, intercepted: true)
        ctx.insert(reach)
        try? ctx.save()
        return reach.id
    }
}
