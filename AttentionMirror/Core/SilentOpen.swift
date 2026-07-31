import Foundation
import SwiftData

/// Records the silent branches of the gate (0045, slimmed 0054). Every automation
/// fire is a real event; only one of the silent ones still mints a row:
///
/// - **`.cooldown`** — the app opened inside the window a prior reach left. The same
///   reach; nothing new to record ("did it open" is not a metric we track — 0054).
/// - **`.paused`** — the app opened while globally paused, no interception: a new
///   `Reach` with `intercepted == false`.
enum SilentOpen {
    @MainActor
    static func record(_ reason: InterceptionGate.Reason, targetId: UUID?, surface: String) {
        // 0059 — a `SelfOpen` guard sat here, swallowing the one automation fire that
        // the custom-app form's "Test return" button provoked. That button was the
        // only thing in the app that ever launched another app on purpose, so with it
        // gone the guard had no producer and went with it.
        switch reason {
        case .cooldown:
            return
        case .paused:
            let ctx = AppDatabase.shared.context
            let target = targetId.flatMap { TargetStore.shared.target(id: $0) }
            let reach = Reach(target: target, at: Date(), surface: surface,
                              intercepted: false)
            ctx.insert(reach)
            try? ctx.save()
        }
    }
}
