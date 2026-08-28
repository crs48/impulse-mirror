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
    private static let modelsDefaultsKey = "review.provisionedModels"
    private static let expiryDefaultsKey = "review.provisionedExpiry"

    /// The deployed desk. **One URL for both configurations**: 0044 designed a
    /// staging environment (Apple sandbox, its own Postgres, a low-balance
    /// OpenRouter account) and it was never created, so a DEBUG build talks to
    /// the same service — and the same ledger and the same balance — as release.
    /// Split this the day a staging service exists; until then a comment beats a
    /// hostname that resolves to nothing, which is what was here before (0053).
    ///
    /// DEBUG builds accept `-deskBaseURL http://localhost:PORT` (0056), which is
    /// what `scripts/verify-weekly-review.sh` points at a locally-booted desk,
    /// **or** the `AM_DESK_BASE_URL` environment variable (0061), which is what
    /// `scripts/verify-paid-loop.sh` uses.
    ///
    /// Two mechanisms because the two harnesses drive the app differently and
    /// only one of them can pass launch arguments. The paid loop's purchase
    /// needs `SKTestSession`, `SKTestSession` needs a test process, and a test
    /// process launched by `xcodebuild test` inherits an environment but not an
    /// argument vector. `LiveDeskCanaryTests` already reads its configuration
    /// this way, so the channel is one this repo has proven rather than a new one.
    ///
    /// Release ignores both entirely — a shipping build must not be steerable to
    /// another server by anything, including itself.
    static var deskBaseURL: URL {
        #if DEBUG
        if let override = DebugOverride.url(argument: "-deskBaseURL",
                                            environment: "AM_DESK_BASE_URL") {
            return override
        }
        #endif
        return URL(string: "https://attention-mirror-production.up.railway.app")!
    }

    /// What the desk hands back. `models` and `expiresAt` arrived with 0056 and
    /// are optional so a build can talk to a desk that predates them — and, more
    /// to the point, so a desk rollback does not brick every install mid-week.
    struct Grant: Codable {
        let key: String
        let model: String
        /// The primary model followed by its fallbacks, in preference order.
        let models: [String]?
        /// When the provider stops honouring the key. Absent means an older
        /// desk; `store` then assumes a week, which errs towards renewing early
        /// rather than holding a corpse.
        let expiresAt: Date?

        var modelList: [String] {
            let list = (models ?? []).filter { !$0.isEmpty }
            return list.isEmpty ? [model] : list
        }
    }

    /// The cached key, if we have one — **regardless of expiry**. Callers that
    /// care whether it still works want `currentIfValid()`; this one exists for
    /// the places that need to know a key is physically present, like deciding
    /// whether a 429 is bad news.
    ///
    /// Reads the process memo first. `KeychainItem` stores with
    /// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, so a read on a locked
    /// device fails — and the background pre-warm (0050) is the caller most
    /// likely to be running locked. Without the memo, one locked wake looks
    /// exactly like "no key", and the app would ask the desk for a replacement
    /// it already has. Unlike `pilotId`'s mirror, this one is **in memory only**:
    /// the key is a credential, and a credential does not belong in UserDefaults.
    static func current() -> String? {
        if let memo = memoizedKey { return memo }
        let stored = KeychainItem.get(keychainKey)
        memoizedKey = stored
        return stored
    }

    /// The cached key if it is still inside its lifetime. An expired key is not
    /// a key: OpenRouter will refuse it, and treating it as present is precisely
    /// the bug that let a dead credential sit in the Keychain forever (0056).
    static func currentIfValid(now: Date = Date()) -> String? {
        guard let key = current(), let expiry = currentExpiry() else { return nil }
        return now < expiry ? key : nil
    }

    /// The model id the desk last told us to use (server-side model swap, 0038).
    static func currentModel() -> String? {
        UserDefaults.standard.string(forKey: modelDefaultsKey)
    }

    /// Every model the desk offered, in preference order. The writer walks this
    /// before giving up on a week, so a retired primary costs one renewal cycle
    /// rather than an App Store review.
    static func currentModels() -> [String] {
        let stored = UserDefaults.standard.stringArray(forKey: modelsDefaultsKey) ?? []
        if !stored.isEmpty { return stored }
        return currentModel().map { [$0] } ?? []
    }

    /// When the cached key stops working, if we know.
    static func currentExpiry() -> Date? {
        let seconds = UserDefaults.standard.double(forKey: expiryDefaultsKey)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }

    /// Is it time to ask for the next key? True inside the renewal window — the
    /// last `renewalWindow` of the key's life — and true whenever there is no
    /// usable key at all.
    ///
    /// The window is deliberately the same width as the desk's overlap
    /// (`KEY_LIFE_DAYS - REISSUE_AFTER_DAYS` = 3 days): open it any
    /// earlier and the desk refuses with a 429 every wake; open it any later and
    /// there is no slack left for a desk that happens to be down.
    static let renewalWindow: TimeInterval = 3 * 86_400

    static func needsRenewal(now: Date = Date()) -> Bool {
        guard current() != nil, let expiry = currentExpiry() else { return true }
        // `+ jitter`, not `- jitter`. Subtracting would move the renewal EARLIER
        // than the desk's seven-day rule permits, and the device would collect
        // 429s for its trouble. Jitter may only ever delay.
        return now >= expiry.addingTimeInterval(-renewalWindow + renewalJitter())
    }

    /// Per-install jitter, 0…6 hours, derived from the pilot id so it is stable
    /// without being stored (0056).
    ///
    /// Every install in a timezone becomes renewal-eligible within the same hour
    /// of Sunday evening, and the desk answers each request with an OpenRouter
    /// mint. Spreading the *renewal* decision flattens that spike; the
    /// generation itself is never jittered, because a user is waiting on it.
    ///
    /// Added to the window rather than subtracted: jitter may only make a device
    /// renew **later**, never earlier than the desk will allow.
    static func renewalJitter() -> TimeInterval {
        var hash: UInt64 = 5381
        for byte in pilotId().utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return TimeInterval(hash % (6 * 3600))
    }

    /// Exchange a subscription JWS for a capped key. Stores it (this device
    /// only) and returns the grant. Throws `ReviewError.missingKey` on a 403
    /// (not entitled) so callers can distinguish "not paying" from a transport
    /// failure.
    ///
    /// **Not the shipping entry point** — that is `obtainEntitled`, which
    /// coalesces concurrent callers. This is the bare request, kept public for
    /// `DeskContractTests`, which asserts one status code at a time.
    ///
    /// A 429 is `already_issued_this_week` (0061 brought the pilot's weekly rule
    /// to the paid route). Like the pilot's, it is answered from cache when
    /// there is a usable key, and is `.missingKey` rather than a fault when
    /// there is not: no key is coming this week, which is a situation, not a
    /// breakage.
    @discardableResult
    static func obtain(jws: String, session: URLSession = .shared,
                       now: Date = Date()) async throws -> Grant {
        var req = URLRequest(url: deskBaseURL.appendingPathComponent("v1/key"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["jws": jws])

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 { throw ReviewError.missingKey }
        if status == 429 {
            if let cached = currentIfValid(now: now), let model = currentModel() {
                return Grant(key: cached, model: model,
                             models: currentModels(), expiresAt: currentExpiry())
            }
            throw ReviewError.missingKey
        }
        guard status == 200 else {
            throw ReviewError.upstream(status: status, message: "entitlement desk")
        }
        // Decoded BEFORE anything is written, for the reason `requestPilotGrant`
        // spells out: a 200 whose body we cannot read must leave the cache
        // exactly as it was.
        let grant = try decodeGrant(data)
        store(grant)
        return grant
    }

    /// The shipping paid-path entry point (0061): exchange a **fresh** JWS for a
    /// key, with concurrent callers coalesced into one request.
    ///
    /// The coalescing is not optional. Four wake sources race by design — that
    /// redundancy is what makes "late is fine, missing is not" true — and
    /// `obtain` suspends at the network call, so a second caller arriving during
    /// that suspension sees no cached key and asks again. The desk has no lock
    /// either, so both requests find no prior row and both mint; the device
    /// keeps one and the other is an orphan burning against the account balance.
    /// `verify-weekly-review.sh` found exactly this on the pilot path on its
    /// first run, and the paid path would have re-earned it.
    ///
    /// `clearFirst` chooses between the two correct behaviours for a failed mint:
    ///
    /// - **Renewing a still-valid key** (`false`): keep what we have. That is
    ///   what the desk's three-day overlap is *for* — an unreachable desk must
    ///   not cost a review the key in hand can still write.
    /// - **Replacing a dead or missing key** (`true`): clear first. There is
    ///   nothing to lose, and holding a corpse the Keychain reports as healthy
    ///   is the longest-lived bug this pipeline has had (0056).
    @MainActor
    @discardableResult
    static func obtainEntitled(jws: String,
                               session: URLSession = .shared,
                               now: Date = Date()) async throws -> Grant {
        if let existing = inFlightGrant { return try await existing.value }
        let clearFirst = currentIfValid(now: now) == nil
        let task = Task { () throws -> Grant in
            if clearFirst { clear() }
            return try await obtain(jws: jws, session: session, now: now)
        }
        inFlightGrant = task
        defer { inFlightGrant = nil }
        return try await task.value
    }

    /// Re-provision after OpenRouter rejects the cached key (401/403): a lapse,
    /// a rotation from another device, or a tampered cap. The caller supplies a
    /// fresh JWS; on failure there is no model writer, and the week fails
    /// honestly rather than being written by something else (0056).
    @discardableResult
    static func refresh(jws: String, session: URLSession = .shared) async throws -> Grant {
        invalidate()
        return try await obtain(jws: jws, session: session)
    }

    /// Persist a grant. Key in the Keychain, everything else in UserDefaults —
    /// the model ids and the expiry are not secrets, and the expiry in
    /// particular has to be readable on a locked device to decide whether a
    /// background wake should renew.
    static func store(_ grant: Grant) {
        memoizedKey = grant.key
        KeychainItem.set(grant.key, for: keychainKey)
        UserDefaults.standard.set(grant.model, forKey: modelDefaultsKey)
        UserDefaults.standard.set(grant.modelList, forKey: modelsDefaultsKey)
        // A desk that predates 0056 sends no expiry. Assume a week: that renews
        // early rather than late, which is the safe direction — the desk's own
        // rule is the thing that stops us asking too often.
        let expiry = grant.expiresAt ?? Date().addingTimeInterval(7 * 86_400)
        UserDefaults.standard.set(expiry.timeIntervalSince1970, forKey: expiryDefaultsKey)
    }

    /// Discard a key the provider has stopped honouring, so the next wake
    /// re-provisions (0056).
    ///
    /// **Nothing did this before, and that was the single longest-lived bug in
    /// the pipeline.** A key deleted upstream stayed in the Keychain forever,
    /// `hasProvisionedKey` kept reporting true, and every subsequent week fell
    /// silently to the template floor — permanently, on every install, with no
    /// signal anywhere.
    ///
    /// Deliberately keeps the pilot id: the desk's one-key-per-week rule is
    /// counted against it, and minting a fresh id to escape a refusal is exactly
    /// the abuse the rule exists to bound.
    static func invalidate() {
        clear()
        Log.review.notice("desk key invalidated — re-provisioning on the next wake")
    }

    static func clear() {
        memoizedKey = nil
        KeychainItem.delete(keychainKey)
        UserDefaults.standard.removeObject(forKey: modelDefaultsKey)
        UserDefaults.standard.removeObject(forKey: modelsDefaultsKey)
        UserDefaults.standard.removeObject(forKey: expiryDefaultsKey)
    }

    /// In-memory only, on purpose — see `current()`.
    private static var memoizedKey: String?

    /// The desk sends `expiresAt` as an ISO 8601 string; everything else is
    /// plain. Factored out so `obtain` and `obtainPilot` cannot drift.
    private static func decodeGrant(_ data: Data) throws -> Grant {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Grant.self, from: data)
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
    /// one grant per week — and it must reach exactly two endpoints, and no
    /// others: `/v1/pilot-key` and, since 0063, `/v1/receipt`. (`privacy.md` and
    /// the in-app disclosure both say two; keep all three in step.) In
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
    /// Grants in flight, so two callers arriving at once ask the desk **once**.
    ///
    /// Shared with the paid path since 0061, deliberately: a pilot grant and an
    /// entitled grant must never be in flight together either, and one variable
    /// makes that true by construction rather than by two variables agreeing.
    ///
    /// Found by `scripts/verify-weekly-review.sh` on its first run: a clean
    /// install minted *two* keys. The wake sources race by design — that is the
    /// redundancy the pipeline depends on — and `obtainPilot` suspends at the
    /// network call, so a second caller arriving during that suspension sees no
    /// cached key and asks again. The desk has no lock either, so both requests
    /// find no prior row and both mint; the device keeps one and the other is an
    /// orphan burning against the daily cap.
    ///
    /// Exactly the shape of `WeeklyReviewCoordinator.inFlight`, and for exactly
    /// the same reason. `@MainActor`, so check-then-insert is atomic.
    @MainActor
    private static var inFlightGrant: Task<Grant, Error>?

    @MainActor
    @discardableResult
    static func obtainPilot(id: String? = nil,
                            token: String = "",
                            session: URLSession = .shared,
                            now: Date = Date()) async throws -> Grant {
        if let existing = inFlightGrant { return try await existing.value }
        let task = Task { try await requestPilotGrant(id: id, token: token,
                                                      session: session, now: now) }
        inFlightGrant = task
        defer { inFlightGrant = nil }
        return try await task.value
    }

    @MainActor
    private static func requestPilotGrant(id: String?,
                                          token: String,
                                          session: URLSession,
                                          now: Date) async throws -> Grant {
        var req = URLRequest(url: deskBaseURL.appendingPathComponent("v1/pilot-key"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "x-pilot-token") }
        req.httpBody = try JSONEncoder().encode(["pilotId": id ?? pilotId()])

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0

        // 429 is the weekly rule working, not a failure: this install already
        // has its key for the week. If it is still cached AND still inside its
        // lifetime, that is the answer — re-asking is what got us the 429.
        if status == 429 {
            if let cached = currentIfValid(now: now), let model = currentModel() {
                return Grant(key: cached, model: model,
                             models: currentModels(), expiresAt: currentExpiry())
            }
            // 429 with nothing usable is still not a transport failure — it is
            // the weekly rule, and the honest reading is "no key is coming this
            // week", not "the desk broke". Reported as `.missingKey` so the
            // ledger and the Diagnostics copy stop calling it a fault (0056).
            throw ReviewError.missingKey
        }
        // 404 means the desk has PILOT_MODE off. Surfaced as `.missingKey`
        // rather than an upstream error because it is the same situation as
        // "not entitled" from the caller's point of view: no key is coming.
        if status == 404 { throw ReviewError.missingKey }
        guard status == 200 else {
            throw ReviewError.upstream(status: status, message: "pilot desk")
        }

        // Decoded BEFORE anything is written: a 200 whose body we cannot read
        // must leave the cache exactly as it was. A half-applied grant — key
        // stored, model missing — is worse than no grant, because the resolver
        // would then hold a key it cannot use and never ask for another.
        let grant = try decodeGrant(data)
        store(grant)
        return grant
    }
}

extension OpenRouterWriter {
    /// Build the production writer from a desk-issued key and the grant's model
    /// list (0056). One model is the common case and produces a plain
    /// `OpenRouterWriter`; more than one wraps them in a `ModelChainWriter` so a
    /// retired primary costs a retry rather than the week.
    static func provisioned(key: String,
                            models: [String],
                            systemPrompt: String) -> ReviewWriter {
        let writers = models.map {
            provisioned(key: key, modelId: $0, systemPrompt: systemPrompt)
        }
        return writers.count == 1 ? writers[0] : ModelChainWriter(writers: writers)
    }

    /// Build the production writer from a desk-issued key and one model id. Same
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
