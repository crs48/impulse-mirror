import Foundation

/// The one place extension messages are interpreted (0033/0034). Two transports
/// deliver the same JSON messages: Safari's native-messaging handler
/// (`SafariWebExtensionHandler`, iOS + macOS) and the Mac app's localhost
/// WebSocket bridge for Chromium browsers (`LocalBridgeServer`). Both delegate
/// here so the rules/grace/capture semantics can never drift between browsers.
///
/// Compiled into the app AND the Safari extension targets — keep it
/// SwiftData-free and dependency-free (App Group only).
enum WebBridgeCore {
    /// Handle one extension message; returns the JSON-safe reply.
    static func handle(_ message: [String: Any]?, suite: UserDefaults = AppGroup.defaults) -> [String: Any] {
        // Every message proves the extension is alive — the setup guide's
        // "✓ working" check reads this stamp (enablement is unqueryable).
        WebExtensionVerification.recordContact(suite: suite)

        switch message?["kind"] as? String {

        case "ping":      // pairing probe from the Chromium bridge (0034)
            return ["ok": true]

        case "pullRules":
            return [
                "rules": suite.array(forKey: AppGroup.webRulesKey) ?? [],
                "passes": WebGrace.activePasses(suite: suite),
            ]

        case "checkPass":
            guard let id = ruleId(in: message) else { return [:] }
            return ["passUntil": WebGrace.passUntil(id, suite: suite)?.timeIntervalSince1970 ?? 0]

        case "proceed":
            guard let id = ruleId(in: message) else { return [:] }
            let minutes = message?["passMinutes"] as? Int ?? WebGrace.defaultPassMinutes
            WebGrace.grantPass(id, minutes: minutes, suite: suite)
            return ["ok": true]

        case "putdown":
            guard let id = ruleId(in: message) else { return [:] }
            WebGrace.stampBounce(id, suite: suite)
            return ["ok": true]

        case "capture":   // toolbar popup — same inbox as the share sheet
            guard let host = message?["host"] as? String, host.contains(".") else { return [:] }
            WebCaptureInbox.append(host: host,
                                   path: message?["path"] as? String ?? "",
                                   scope: message?["scope"] as? String ?? WebMatchScope.domain,
                                   suite: suite)
            return ["ok": true]

        default:
            return [:]
        }
    }

    private static func ruleId(in message: [String: Any]?) -> UUID? {
        (message?["ruleId"] as? String).flatMap(UUID.init)
    }
}
