import Foundation

/// The client half of the entitlement desk protocol (0043 Move 3 / 0044): trade
/// a StoreKit 2 subscription proof for a per-install OpenRouter key capped at
/// pennies per week, cache it in the Keychain, and talk to OpenRouter directly
/// thereafter. Review content never touches our server; only the JWS does.
///
/// The StoreKit purchase flow (0043 Move 1) supplies the `jws` — this type does
/// not import StoreKit, so it stays testable and cross-platform. The live
/// sandbox round trip needs a deployed desk and a real purchase (0044 blocks
/// those on external setup).
enum ProvisionedKey {
    private static let keychainKey = "openrouter.provisioned"
    private static let modelDefaultsKey = "review.provisionedModel"

    /// DEBUG/TestFlight builds hit staging (Apple sandbox); release hits
    /// production. The URLs are filled in once the desk is deployed (0044).
    static var deskBaseURL: URL {
        #if DEBUG
        URL(string: "https://attention-mirror-desk-staging.up.railway.app")!
        #else
        URL(string: "https://attention-mirror-desk.up.railway.app")!
        #endif
    }

    struct Grant: Codable {
        let key: String
        let model: String
    }

    /// The cached key, if we have one. Present after a successful `obtain`.
    static func current() -> String? { KeychainItem.get(keychainKey) }

    /// The model id the desk last told us to use (server-side model swap, 0038).
    static func currentModel() -> String? {
        UserDefaults.standard.string(forKey: modelDefaultsKey)
    }

    /// Exchange a subscription JWS for a capped key. Stores it (this device
    /// only) and returns the grant. Throws `ReviewError.missingKey` on a 403
    /// (not entitled) so callers can distinguish "not paying" from a transport
    /// failure.
    @discardableResult
    static func obtain(jws: String, session: URLSession = .shared) async throws -> Grant {
        var req = URLRequest(url: deskBaseURL.appendingPathComponent("v1/key"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["jws": jws])

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 { throw ReviewError.missingKey }
        guard status == 200 else {
            throw ReviewError.upstream(status: status, message: "entitlement desk")
        }
        let grant = try JSONDecoder().decode(Grant.self, from: data)
        KeychainItem.set(grant.key, for: keychainKey)
        UserDefaults.standard.set(grant.model, forKey: modelDefaultsKey)
        return grant
    }

    /// Re-provision after OpenRouter rejects the cached key (401/403): a lapse,
    /// a rotation from another device, or a tampered cap. The caller supplies a
    /// fresh JWS; on failure the review falls to the on-device template floor.
    @discardableResult
    static func refresh(jws: String, session: URLSession = .shared) async throws -> Grant {
        KeychainItem.delete(keychainKey)
        return try await obtain(jws: jws, session: session)
    }

    static func clear() {
        KeychainItem.delete(keychainKey)
        UserDefaults.standard.removeObject(forKey: modelDefaultsKey)
    }
}

extension OpenRouterWriter {
    /// Build the production writer from a desk-issued key and model id. Same
    /// client and wire format as the lab's BYOK path; the only difference is
    /// where the key came from.
    static func provisioned(key: String, modelId: String, systemPrompt: String) -> OpenRouterWriter {
        OpenRouterWriter(
            client: OpenRouterClient(apiKey: key),
            // The desk vouches for the model; catalog metadata (pricing,
            // structured-output flag) is irrelevant once a model is chosen.
            model: OpenRouterClient.Model(
                id: modelId, name: modelId,
                promptPricePerToken: 0, completionPricePerToken: 0,
                supportsStructuredOutputs: true),
            systemPrompt: systemPrompt)
    }
}
