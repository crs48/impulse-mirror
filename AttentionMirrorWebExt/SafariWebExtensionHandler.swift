import SafariServices

/// The native side of the Safari Web Extension (0033) — the bridge between the
/// JS world and the App Group. This process is short-lived (spawned per
/// message) and sandboxed away from the app: it reads the rules the app
/// published, mirrors grace passes both ways, and appends visit slices and
/// popup captures for the app to ingest on its next foreground. It never
/// touches SwiftData and can never launch the app.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {

    func beginRequest(with context: NSExtensionContext) {
        let message = (context.inputItems.first as? NSExtensionItem)?
            .userInfo?[SFExtensionMessageKey] as? [String: Any]

        // Every message proves the extension is alive — the setup guide's
        // "✓ working" check reads this stamp (enablement is unqueryable).
        WebExtensionVerification.recordContact()

        let reply = handle(message)

        let item = NSExtensionItem()
        item.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [item])
    }

    private func handle(_ message: [String: Any]?) -> [String: Any] {
        let suite = AppGroup.defaults
        switch message?["kind"] as? String {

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

        case "slice":
            guard let id = ruleId(in: message),
                  let secs = message?["secs"] as? Double, secs > 0,
                  !isSensitive(id, suite: suite)      // sensitive rules are never measured
            else { return [:] }
            WebVisitOutbox.append([
                "ruleId": id.uuidString,
                "secs": secs,
                "at": message?["at"] as? Double ?? Date().timeIntervalSince1970,
                "tab": message?["tab"] as? String ?? "",
                "kind": message?["sliceKind"] as? String ?? "hidden",
            ])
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

    private func ruleId(in message: [String: Any]?) -> UUID? {
        (message?["ruleId"] as? String).flatMap(UUID.init)
    }

    private func isSensitive(_ id: UUID, suite: UserDefaults) -> Bool {
        let rules = suite.array(forKey: AppGroup.webRulesKey) as? [[String: Any]] ?? []
        return rules.first { $0["id"] as? String == id.uuidString }?["sensitive"] as? Bool ?? false
    }
}
