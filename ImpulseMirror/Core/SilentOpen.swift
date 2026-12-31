import Foundation
import SwiftData

/// Records the silent branches of the gate (0045, slimmed 0054). Every automation
/// fire is a real event; only one of the silent ones still mints a row:
///
/// - **`.cooldown`** — the app opened inside the window a prior reach left. The same
///   reach; nothing new to record ("did it open" is not a metric we track — 0054).
/// - **`.paused`** — the app opened while globally paused, no interception: a new
///   `Reach` with `intercepted == false`.
/// - **`.countingOnly` (0090)** — the mirror's style is Silent, or this device
///   has not allowed notifications and the mirror is Minimal or a Standard one
///   inside its screen cooldown (0094). Same row as a paused fire: a reach
///   with no surface. What differs is upstream, in the gate, where this branch
///   arms the 20-second cooldown and the paused one does not.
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

    /// The notify path's row (0090): minted BEFORE the notification is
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

    /// The notification did not go out after all (review, 2026-09-07).
    ///
    /// `recordAsked` writes the row before delivery, because counting must not
    /// wait on an answer — so when delivery then fails, the row is left
    /// claiming a surface that never appeared. This corrects it in place: the
    /// reach stands (the app really was opened) and `intercepted` becomes
    /// false, which is what that field has always meant.
    ///
    /// The reachable case is a stale permission cache: notifications turned
    /// off in iOS Settings while we were backgrounded, so the gate still
    /// believed it could post.
    @MainActor
    static func markUnasked(_ reachId: UUID) {
        let ctx = AppDatabase.shared.context
        var d = FetchDescriptor<Reach>(predicate: #Predicate { $0.id == reachId })
        d.fetchLimit = 1
        guard let reach = (try? ctx.fetch(d))?.first else { return }
        reach.intercepted = false
        try? ctx.save()
    }
}
