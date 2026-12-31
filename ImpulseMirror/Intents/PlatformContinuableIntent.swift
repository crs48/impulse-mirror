import AppIntents
#if os(macOS)
import AppKit
#endif

#if os(iOS)
/// iOS: the real background-first escalation protocol (0001/0013).
typealias PlatformContinuableIntent = ForegroundContinuableIntent

/// Bring Impulse Mirror forward to host the reflection, on behalf of the
/// "Reflect Before Opening" action. iOS 26 can do this seamlessly (no confirmation
/// tap); earlier versions require the user to confirm.
///
/// ⚠️ TEST ON DEVICE — BOTH BRANCHES BEHAVE DIFFERENTLY PER iOS VERSION.
/// Shortcuts automations don't run in the simulator, so neither path can be
/// verified here. Confirm separately:
///   • iOS 26+: `continueInForeground(alwaysConfirm: false)` should foreground
///     with NO extra tap when the automation fires (verify it's truly seamless).
///   • iOS 17–25: `requestToContinueInForeground()` — verify the reflection still
///     appears (it may require a one-tap "continue" confirmation) and that the
///     cooldown skip path stays in the background (loop stays broken).
extension ForegroundContinuableIntent {
    func escalateToForeground() async throws {
        // 0094: marked here rather than in the intent, so that both of its
        // ways forward (a reflection, incomplete setup) are covered.
        try await Visit.shared.whileBroughtForward {
            if #available(iOS 26.0, *) {
                try await continueInForeground(alwaysConfirm: false)
            } else {
                try await requestToContinueInForeground()
            }
        }
    }
}
#else
/// macOS (0034): `ForegroundContinuableIntent` doesn't exist natively — and isn't
/// needed. App Intents run in the app's own process on the Mac, and the reflection
/// presents in the non-activating `ReflectionPanel`, which fronts without stealing
/// focus. "Escalation" is therefore a best-effort activation request (cooperative
/// activation may decline it; the panel shows either way). This exists for the
/// Tahoe Shortcuts parity track — NSWorkspace observation is the primary transport.
protocol PlatformContinuableIntent: AppIntent {}

extension PlatformContinuableIntent {
    func escalateToForeground() async throws {
        await MainActor.run { NSApp?.activate() }
    }
}
#endif
