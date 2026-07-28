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
        // A deliberate self-open we triggered (e.g. "Test return") fires the
        // automation but isn't a reach — swallow the one fire it provokes.
        if SelfOpen.consumeIfActive() { return }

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

/// One-shot, cross-process guard for an app-launch **we** trigger (currently only
/// "Test return" while adding a custom app). The launch fires the automation, but it
/// isn't a reach — mark it, and `SilentOpen` swallows the single fire it provokes.
enum SelfOpen {
    private static let stamps = StampWindow(namespace: "selfOpen", window: RetriggerGuard.window)

    static func mark() { stamps.stampAny() }

    /// True (and disarmed) if a self-open is pending — one-shot, so a genuine open
    /// moments later isn't also swallowed.
    static func consumeIfActive() -> Bool {
        guard stamps.isWithin(nil) else { return false }
        stamps.clearAny()
        return true
    }
}
