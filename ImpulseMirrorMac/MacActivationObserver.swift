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
              let target = TargetStore.shared.target(bundleId: bundleId)
        else { return }
        // 0083 WP2 (TRANSITIONAL) — the study-scope consult, BEFORE the
        // tracked check, symmetric with the iOS seams: no studies ever →
        // legacy behavior unchanged; any study → only the active study's app
        // intercepts, and everything else passes through recorded-nothing.
        // A study is device-local (0082): a phone-purchased study never makes
        // this Mac's activations `.active`, so during one the Mac records
        // nothing — the explicit symmetry 0082's validation list wants.
        // Full rule and the Wave 3 removal plan: `StudyStore.seamAdmits`.
        guard StudyStore.shared.seamAdmits(targetId: target.id) else { return }
        // 0076 — a removed mirror does not intercept on any seam. The lookup
        // above matches tombstones too (so the scope consult can precede this
        // check); the tracked rule itself is unchanged.
        guard target.isTracked else { return }
        // 0035 — the shared decision (pause, then the re-trigger guard, else present),
        // identical to the iOS seams. A silent activation is counted, never shown, so
        // the panel never appears during a paused screen-share.
        switch InterceptionGate.decide(targetId: target.id) {
        case .silent(let reason):
            SilentOpen.record(reason, targetId: target.id, surface: "macAppOpen")
        case .present:
            // Stamp BEFORE presenting: dismissing the panel hands focus straight back
            // to the (still-frontmost) target, which does NOT re-post an activation —
            // but a quick Cmd-Tab away and back would, and that bounce shouldn't
            // re-prompt (same loop-breaker job as the iOS deep-link stamp, 0013).
            RetriggerGuard.stamp(target.id)
            ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: "macAppOpen")
        }
    }
}
#endif
