import Foundation

/// The Safari-extension "✓ working" check (0033), the web sibling of
/// `AutomationVerification`: iOS has no API to ask whether our extension is
/// enabled, so we verify by observed behavior — the handler stamps the suite
/// on every native message, and the setup guide reads the stamp.
///
/// Compiled into the app AND the Safari extension handler.
enum WebExtensionVerification {
    private static let key = "web.extension.lastContactAt"

    static func recordContact(suite: UserDefaults = AppGroup.defaults) {
        suite.set(Date().timeIntervalSince1970, forKey: key)
    }

    static func lastContact(suite: UserDefaults = AppGroup.defaults) -> Date? {
        let epoch = suite.double(forKey: key)
        return epoch > 0 ? Date(timeIntervalSince1970: epoch) : nil
    }
}
