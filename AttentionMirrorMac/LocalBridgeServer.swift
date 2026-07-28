#if os(macOS)
import Foundation
import Network
import AppKit

/// The Chromium bridge (0034): Chrome/Arc/Edge extensions can't reach a
/// sandboxed MAS app over native messaging (the host manifest lives outside
/// our container), so the Mac app listens on **localhost** and the extension's
/// background script speaks the same JSON messages over a WebSocket.
///
/// Security model: 127.0.0.1 only, and every message must carry the pairing
/// token (shown in the menu bar → "Copy browser pairing code", pasted once
/// into the extension popup). Any local process can *connect* — the token plus
/// the protocol's shape (the extension only sends captures/grace messages and
/// receives the tracked-rule list, never secrets) bounds what a stranger could
/// do.
/// Message semantics are `WebBridgeCore` — identical to Safari's handler.
@MainActor
final class LocalBridgeServer {
    static let shared = LocalBridgeServer()
    private init() {}

    /// Fixed port the extension defaults to; the pairing code is just the token.
    static let port: UInt16 = 48620
    private static let tokenKey = "bridge.token"

    private var listener: NWListener?

    /// The pairing token, minted on first use.
    static var token: String {
        if let existing = UserDefaults.standard.string(forKey: tokenKey) { return existing }
        let fresh = UUID().uuidString.lowercased()
        UserDefaults.standard.set(fresh, forKey: tokenKey)
        return fresh
    }

    static func copyPairingCode() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(token, forType: .string)
    }

    func start() {
        guard listener == nil else { return }
        _ = Self.token   // mint eagerly so the pairing code exists before first use
        do {
            let params = NWParameters.tcp
            // Loopback only — never reachable off-machine.
            params.requiredLocalEndpoint = NWEndpoint.hostPort(
                host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
            let ws = NWProtocolWebSocket.Options()
            ws.autoReplyPing = true
            params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .main)
                Task { @MainActor in self?.receive(on: connection) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            // Port taken or denied — the extension degrades to storage-only. Worth
            // recording (0051): "the Chrome extension does nothing" is otherwise a
            // silent, unexplainable failure. The error's *type* only — a description
            // could carry the port and host.
            Log.bridge.error("listener failed: \(type(of: error), privacy: .public)")
            FailureLog.shared.record(.bridgeListenerFailed,
                                     detail: "port=\(Self.port)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil, let data else {
                connection.cancel()
                return
            }
            Task { @MainActor in
                self.handle(data, on: connection)
                self.receive(on: connection)   // keep the port open for the next message
            }
        }
    }

    private func handle(_ data: Data, on connection: NWConnection) {
        var reply: [String: Any] = [:]
        if let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           message["token"] as? String == Self.token {
            reply = WebBridgeCore.handle(message)
            // The bridge runs *inside* the app, so unlike Safari's out-of-process
            // handler we can fold captures into SwiftData right away. "slice"
            // stays only as old-extension compatibility (0054): the message is
            // ignored by WebBridgeCore, and running ingest is a harmless no-op.
            switch message["kind"] as? String {
            case "capture", "slice": WebIngest.run()
            default: break
            }
        } else {
            reply = ["error": "unauthorized"]
        }

        let payload = (try? JSONSerialization.data(withJSONObject: reply)) ?? Data("{}".utf8)
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "reply", metadata: [metadata])
        connection.send(content: payload, contentContext: context,
                        isComplete: true, completion: .contentProcessed { _ in })
    }
}
#endif
