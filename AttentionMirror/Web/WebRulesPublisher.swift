import Foundation

/// Serializes the tracked web rules into the App Group (0033) so the Safari
/// extension can intercept without ever touching SwiftData. The app calls
/// `publish()` on every tracked-set change and on foreground; the extension
/// handler replies to the JS side's `pullRules` with exactly this array.
///
/// Rule shape (plist/JSON-safe, mirrored into `browser.storage.local`):
/// `{id, host, path, scope, passMinutes, sensitive}` — `sensitive` tells the
/// content script to skip duration slices entirely (0002 privacy stance).
@MainActor
enum WebRulesPublisher {
    /// macOS-only upgrade seam (0034): iOS extensions can only *pull*, but the
    /// Mac app can push a "rules changed" nudge to a running extension
    /// (`SFSafariApplication.dispatchMessage`). The Mac entry point installs
    /// the hook; on iOS it stays nil and pull-on-wake remains the transport.
    static var onPublish: (() -> Void)?

    static func publish(suite: UserDefaults = AppGroup.defaults) {
        let rules = WebTargetStore.shared.tracked().map { t -> [String: Any] in
            [
                "id": t.id.uuidString,
                "host": t.host,
                "path": t.path,
                "scope": t.matchScope,
                "passMinutes": WebGrace.defaultPassMinutes,
                "sensitive": t.isSensitive,
            ]
        }
        suite.set(rules, forKey: AppGroup.webRulesKey)
        onPublish?()
    }
}
