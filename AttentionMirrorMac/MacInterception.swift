#if os(macOS)
import AppKit
import Observation
import ServiceManagement

/// The Mac interception agent's switchboard (0034): owns the observer's on/off
/// state (persisted) and the login-item registration, so the menu bar, settings,
/// and app launch all reconcile through one place.
@MainActor
@Observable
final class MacInterception {
    static let shared = MacInterception()
    private init() {}

    private let enabledKey = "mac.interception.enabled"

    /// Observer on/off. Defaults to on — the app's whole point on the Mac.
    private(set) var isEnabled: Bool = UserDefaults.standard.object(forKey: "mac.interception.enabled") as? Bool ?? true
    private(set) var launchesAtLogin: Bool = SMAppService.mainApp.status == .enabled

    /// Apply persisted state at launch (start the observer if enabled).
    func reconcile() {
        if isEnabled { MacActivationObserver.shared.start() }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        UserDefaults.standard.set(on, forKey: enabledKey)
        if on { MacActivationObserver.shared.start() } else { MacActivationObserver.shared.stop() }
    }

    /// Register/unregister as a login item so the observer survives logout/login.
    /// Best-effort: SMAppService can refuse (e.g. user disabled us in System
    /// Settings → Login Items); the getter re-reads real status either way.
    func setLaunchesAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            // Leave state as reported by the system; the toggle re-reads below. But
            // say so (0051): "start at login won't stick" is a real report we would
            // otherwise have nothing to go on for. SMAppService refuses most often
            // because the user disabled us in System Settings → Login Items.
            // One literal: OSLogMessage is not concatenable with `+`.
            Log.interception.error(
                "SMAppService \(on ? "register" : "unregister", privacy: .public) refused: \(type(of: error), privacy: .public)")
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }
}
#endif
