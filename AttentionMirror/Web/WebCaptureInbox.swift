import Foundation

/// The capture inbox (0033): pending "track this site" saves waiting for the
/// app. The Share extension (and later the extension popup, via the handler)
/// appends here; the app drains on foreground into `WebTarget` rows. A plain
/// array-of-dicts in the App Group suite — extensions stay SwiftData-free.
///
/// Compiled into the app AND the Share extension target.
enum WebCaptureInbox {
    static let key = "web.captureInbox"

    struct Capture {
        let host: String
        let path: String
        let scope: String       // WebMatchScope.domain | .page
        let savedAt: Date
    }

    static func append(host: String, path: String, scope: String,
                       suite: UserDefaults = AppGroup.defaults) {
        var inbox = suite.array(forKey: key) as? [[String: Any]] ?? []
        inbox.append([
            "host": host.lowercased(),
            "path": path,
            "scope": scope,
            "savedAt": Date().timeIntervalSince1970,
        ])
        suite.set(inbox, forKey: key)
    }

    /// Read and clear — the app ingests every pending capture in one pass.
    static func drain(suite: UserDefaults = AppGroup.defaults) -> [Capture] {
        let inbox = suite.array(forKey: key) as? [[String: Any]] ?? []
        suite.removeObject(forKey: key)
        return inbox.compactMap { dict in
            guard let host = dict["host"] as? String else { return nil }
            return Capture(host: host,
                           path: dict["path"] as? String ?? "",
                           scope: dict["scope"] as? String ?? "domain",
                           savedAt: Date(timeIntervalSince1970: dict["savedAt"] as? Double ?? 0))
        }
    }
}
