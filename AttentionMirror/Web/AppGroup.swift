import Foundation

/// The shared App Group (0033) — the first in the project, forced by the Safari
/// and Share extensions: they run in separate processes and can't see the app's
/// `UserDefaults.standard` or SwiftData store. Everything the extensions read or
/// write (tracked web rules, grace passes, the capture inbox, the visits outbox)
/// lives in this suite / container; SwiftData stays app-only and the app
/// reconciles on foreground.
///
/// Compiled into the app AND both extension targets — keep it dependency-free.
enum AppGroup {
    /// Sourced from Info.plist (`AppGroupID = $(APP_GROUP_ID)`, injected by
    /// project.yml from Signing.xcconfig) so the code side and the entitlement
    /// share one source of truth and each developer builds against their own
    /// group without editing this file (0036). The literal is only a
    /// test/misconfig fallback — it must match the committed ship default.
    static let id: String =
        (Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
        ?? "group.com.attentionmirror.app"

    /// Falls back to `.standard` so unit tests (and a misconfigured dev build)
    /// degrade to same-process behavior instead of crashing.
    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }

    /// Suite key for the published tracked-rules array — written by the app
    /// (`WebRulesPublisher`), read by the extension handler. Lives here (not on
    /// the publisher) because the publisher is app-only while both sides need
    /// the key.
    static let webRulesKey = "web.rules"
}
