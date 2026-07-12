#if os(macOS)
import AppKit

/// The macOS interception transport (0034): observe every app activation via
/// NSWorkspace — cold launches AND switches to already-running apps — and start
/// a reflection when a tracked app comes forward. Sandbox-safe, no permission
/// prompt, no per-app setup (the whole reason the Mac product skips Shortcuts).
///
/// Notifications only arrive on `NSWorkspace.shared.notificationCenter` (not the
/// default center). This is strictly *reactive*: the target app is already
/// frontmost when we hear about it, so the reflection presents in the
/// non-activating `ReflectionPanel` over it rather than foregrounding us.
@MainActor
final class MacActivationObserver {
    static let shared = MacActivationObserver()
    private init() {}

    private var token: NSObjectProtocol?

    var isRunning: Bool { token != nil }

    func start() {
        guard token == nil else { return }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let bundleId = app?.bundleIdentifier else { return }
            Task { @MainActor in Self.shared.handleActivation(bundleId: bundleId) }
        }
    }

    func stop() {
        if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        token = nil
    }

    private func handleActivation(bundleId: String) {
        // Never reflect on ourselves (dismissing the panel re-activates us), and
        // never stack a second reflection over one already showing.
        guard bundleId != Bundle.main.bundleIdentifier,
              ReflectionRouter.shared.pending == nil,
              let target = TargetStore.shared.tracked(bundleId: bundleId)
        else { return }
        // Paused (0035): count the activation, present nothing — the panel never
        // appears. Same silent-open semantics as the iOS intents.
        if InterceptionPause.isPaused() {
            SilentOpen.log(Outcome.paused, targetId: target.id, surface: "macAppOpen")
            return
        }
        // The guard gates the UI, not the counting (0035): an activation inside
        // the window logs as "cooldown" instead of vanishing.
        guard RetriggerGuard.shouldReflect(target.id) else {
            SilentOpen.log(Outcome.cooldown, targetId: target.id, surface: "macAppOpen")
            return
        }
        // Stamp BEFORE presenting: dismissing the panel hands focus straight back
        // to the (still-frontmost) target, which does NOT re-post an activation —
        // but a quick Cmd-Tab away and back would, and that bounce shouldn't
        // re-prompt (same loop-breaker job as the iOS deep-link stamp, 0013).
        RetriggerGuard.stamp(target.id)
        ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: "macAppOpen")
    }
}
#endif
