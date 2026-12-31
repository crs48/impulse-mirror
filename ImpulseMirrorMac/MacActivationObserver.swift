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
        // 0035 — the shared decision (pause, then the re-trigger guard, else present),
        // identical to the iOS seams. A silent activation is counted, never shown, so
        // the panel never appears during a paused screen-share.
        // 0090 — the Mac collapses `.notification` onto the panel. macOS can
        // post a real UNNotification with a text-input action, so this is a
        // cost decision and not a platform limit: the Mac is not an active
        // product today (Ananta, 2026-09-07). REVISIT BEFORE ANY MAC LAUNCH —
        // a mirror set to Minimal on the phone behaves like Standard here,
        // and the Mac's picker does not say so. The panel is already
        // non-activating, so the quiet promise is roughly kept in the
        // meantime.
        // Collapsed HERE rather than by starving the gate of permission: a
        // `.notification` style with `notificationsAllowed: false` would fall
        // to counting, which is the opposite of what this decision says.
        let style: MirrorStyle = target.mirrorStyle == .notification ? .screen : target.mirrorStyle
        // `false` explicitly: the Mac posts no notifications at all, and the
        // line above has already collapsed `.notification` onto the panel. So
        // the one thing this decides here is that an app inside its screen
        // cooldown is counted and nothing appears (0094).
        let decision = InterceptionGate.decide(targetId: target.id, style: style,
                                               notificationsAllowed: false)
        if decision.armsCooldown { RetriggerGuard.stamp(target.id) }
        if decision.standsInForScreen(of: style) {
            ScreenCooldownState.shared.openedQuietly(target.id)
        }
        switch decision {
        case .silent(let reason):
            SilentOpen.record(reason, targetId: target.id, surface: "macAppOpen")
        case .notify, .present:
            // Stamp BEFORE presenting: dismissing the panel hands focus straight back
            // to the (still-frontmost) target, which does NOT re-post an activation —
            // but a quick Cmd-Tab away and back would, and that bounce shouldn't
            // re-prompt (same loop-breaker job as the iOS deep-link stamp, 0013).
            ReflectionRouter.shared.beginIntercept(targetId: target.id, surface: "macAppOpen")
        }
    }
}
#endif
