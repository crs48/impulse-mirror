import Foundation
import Observation
import SwiftUI

/// The flat privacy model (0054, superseding 0002's per-target `isSensitive`
/// flag): one switch. Everything is already on-device; when this is on, the
/// surfaces that show reflections — the mirror, the journal, and the weekly
/// review — sit behind one `BiometricLock` check. (The export is gated too, but
/// it lives in the Developer section and does not ship: 0066.)
/// Each gated screen holds its own unlock state and resets it when the app
/// backgrounds (scenePhase), so a pocketed phone comes back locked. Turning
/// the lock OFF is itself authenticated (see `SettingsView`) — otherwise
/// whoever holds the unlocked phone could disarm it.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()
    private static let key = "privacy.appLock"

    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }

    /// What the gates actually check: an armed lock on a device that can no
    /// longer authenticate (passcode removed after arming) gates nothing —
    /// honestly, with no lock-screen theater in front of a fail-open prompt
    /// (0054 review, pass 2 residuals). Settings refuses to arm in that state,
    /// so this only diverges from `enabled` when auth was removed later.
    var isActive: Bool { enabled && BiometricLock.isAvailable }

    private init() {
        enabled = UserDefaults.standard.bool(forKey: Self.key)
    }

    /// When a scene-phase change should drop a screen's unlock. iOS backgrounds
    /// cleanly; macOS reports `.inactive` on an app switch and may never reach
    /// `.background` while a window is open, so the Mac re-locks on inactive
    /// too (0054 review, pass 2).
    static func shouldRelock(on phase: ScenePhase) -> Bool {
        #if os(macOS)
        phase != .active
        #else
        phase == .background
        #endif
    }
}
