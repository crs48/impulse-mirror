import SafariServices

/// The native side of the Safari Web Extension (0033) — the bridge between the
/// JS world and the App Group. This process is short-lived (spawned per
/// message) and sandboxed away from the app. All message semantics live in
/// `WebBridgeCore` (0034), shared with the Mac app's Chromium bridge, so the
/// two transports can never drift. It never touches SwiftData and can never
/// launch the app.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {

    func beginRequest(with context: NSExtensionContext) {
        let message = (context.inputItems.first as? NSExtensionItem)?
            .userInfo?[SFExtensionMessageKey] as? [String: Any]

        let reply = WebBridgeCore.handle(message)

        let item = NSExtensionItem()
        item.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [item])
    }
}
