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

    /// The deployed desk. **One URL for both configurations**: 0044 designed a
    /// staging environment (Apple sandbox, its own Postgres, a low-balance
    /// OpenRouter account) and it was never created, so a DEBUG build talks to
    /// the same service — and the same ledger and the same balance — as release.
    /// Split this the day a staging service exists; until then a comment beats a
    /// hostname that resolves to nothing, which is what was here before (0053).
    static var deskBaseURL: URL {
        URL(string: "https://attention-mirror-production.up.railway.app")!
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

    // MARK: - Pilot mode (0053)

    private static let pilotIdKey = "pilot.installId"
    /// The UserDefaults mirror. See `pilotId()` — this is a correctness
    /// mechanism, not a convenience.
    private static let pilotIdDefaultsKey = "pilot.installId.mirror"
    /// Process-lifetime memo, so repeated calls cannot disagree with each other
    /// even if every store below is unavailable for the whole run.
    private static var memoizedPilotId: String?

    /// A per-install opaque id for the payment-free pilot.
    ///
    /// This **is** an identifier — that is the point, it is how the desk counts
    /// one grant per week — and it must reach exactly one endpoint. In
    /// particular it must never travel with a research contribution: 0052's
    /// whole claim is that no column can join a `contributions` row to the
    /// entitlement ledger, and a pilot id in a payload would be that column.
    /// `TelemetryTests` asserts the absence rather than trusting this comment.
    ///
    /// **Stability is the property that matters, and the Keychain alone does not
    /// provide it.** `KeychainItem` stores with
    /// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, so a read on a locked
    /// device fails — and the background pre-warm (0050) is precisely the caller
    /// most likely to run locked. A naive read-or-mint therefore mints a *fresh*
    /// uuid on every locked wake: a new ledger row per attempt on the server, and
    /// a one-per-week rule that never triggers. CI caught this; a simulator with
    /// a warm keychain does not.
    ///
    /// Hence three layers, most durable first: the Keychain (survives reinstall),
    /// a UserDefaults mirror (readable when locked), and an in-process memo. The
    /// mirror is not a privacy downgrade — the id is an opaque random token, not
    /// a credential; its Keychain home is about durability, not secrecy.
    static func pilotId() -> String {
        if let memo = memoizedPilotId { return memo }
        if let stored = KeychainItem.get(pilotIdKey)
            ?? UserDefaults.standard.string(forKey: pilotIdDefaultsKey) {
            memoizedPilotId = stored
            // Heal whichever layer was missing — e.g. the Keychain write that
            // failed while locked, now that we are evidently unlocked.
            KeychainItem.set(stored, for: pilotIdKey)
            UserDefaults.standard.set(stored, forKey: pilotIdDefaultsKey)
            return stored
        }
        let minted = UUID().uuidString
        memoizedPilotId = minted
        KeychainItem.set(minted, for: pilotIdKey)
        UserDefaults.standard.set(minted, forKey: pilotIdDefaultsKey)
        return minted
    }

    /// Trade the pilot id for a capped key — the same grant `obtain(jws:)`
    /// makes, without a purchase. Same storage, same `Grant`; only the proof
    /// differs, and there is one fewer failure mode because Apple is not
    /// involved.
    ///
    /// `token` is the optional shared secret; pass "" when the desk has none
    /// configured. It ships in the binary, so it keeps the route off the open
    /// internet and nothing more.
    @discardableResult
    static func obtainPilot(token: String = "",
                            session: URLSession = .shared) async throws -> Grant {
        var req = URLRequest(url: deskBaseURL.appendingPathComponent("v1/pilot-key"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "x-pilot-token") }
        req.httpBody = try JSONEncoder().encode(["pilotId": pilotId()])

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0

        // 429 is the weekly rule working, not a failure: this install already
        // has its key for the week. If it is still in the Keychain, that is the
        // answer — re-asking is what got us the 429.
        if status == 429, let cached = current(), let model = currentModel() {
            return Grant(key: cached, model: model)
        }
        // 404 means the desk has PILOT_MODE off. Surfaced as `.missingKey`
        // rather than an upstream error because it is the same situation as
        // "not entitled" from the caller's point of view: no key is coming, and
        // the review falls to the on-device template floor.
        if status == 404 { throw ReviewError.missingKey }
        guard status == 200 else {
            throw ReviewError.upstream(status: status, message: "pilot desk")
        }

        let grant = try JSONDecoder().decode(Grant.self, from: data)
        KeychainItem.set(grant.key, for: keychainKey)
        UserDefaults.standard.set(grant.model, forKey: modelDefaultsKey)
        return grant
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
            systemPrompt: systemPrompt,
            // 0053 — **not** the default `false`. Without deck mode the model is
            // never sent a card manifest, so it returns no card copy, and
            // `CardDeck.build` fills every slot from `TemplateWriter.deckCopy`
            // — producing a carousel byte-identical to the offline floor while
            // `StoredReview.writer` names the model. A successful run and a
            // failed one would look the same, which is the one thing an
            // end-to-end test cannot afford.
            deckMode: true)
    }
}
