import Foundation

/// Which writer generates this week's review (0053, narrowed by 0056).
///
/// The 0043 precedence, minus the tracks that have not landed:
/// **PCC (0039 Track B) → provisioned → nothing.** Only the middle one exists
/// today, so this is a one-case decision with a comment where the other goes.
///
/// The third case used to be `TemplateWriter`, and its removal is the point of
/// 0056: a fallback that renders a complete, polished review makes a broken
/// pipeline indistinguishable from a healthy one, to the user *and* to us. With
/// no floor, `current()` returns nil when there is no usable key, and a week
/// nobody can write is a week reported as failed.
///
/// Cheap and synchronous on purpose. It inspects cached credentials and nothing
/// else — no network, no `await` — so `WeeklyReviewCoordinator`'s `writer`
/// parameter stays a plain value that a test can substitute. **Obtaining** a key
/// is a separate, explicit step (`ensureProvisioned`); a resolver that silently
/// provisioned would turn every foreground into a desk request.
///
/// The `.byok` lab key is deliberately NOT consulted. A developer with a key
/// pasted into the Review Lab should not thereby change what the shipping
/// weekly-review path does — the lab is a lab, and a writer that switches based
/// on a debug screen's state is a debugging nightmare rather than a feature.
enum ReviewWriterResolver {
    /// The writer for a generation starting now, or nil when no key is usable.
    ///
    /// Nil is not a degraded mode with a fallback behind it — it is a failure,
    /// and the caller records it as one.
    static func current(promptVersion: String = ReviewPrompt.current,
                        now: Date = Date()) -> ReviewWriter? {
        guard let key = ProvisionedKey.currentIfValid(now: now) else { return nil }
        let models = ProvisionedKey.currentModels()
        guard !models.isEmpty else { return nil }

        return OpenRouterWriter.provisioned(
            key: key,
            models: models,
            systemPrompt: ReviewPrompt.text(version: promptVersion))
    }

    /// Whether a model writer is available right now — for status copy and the
    /// DEBUG affordances, so they can say "desk key present" without
    /// constructing a writer to find out. An expired key is not present.
    static var hasProvisionedKey: Bool {
        ProvisionedKey.currentIfValid() != nil && !ProvisionedKey.currentModels().isEmpty
    }

    /// Make sure a usable key exists before a generation decides which writer to
    /// use.
    ///
    /// **Without this the pilot cannot work at all.** `current()` reads a cached
    /// key and nothing in the shipping path ever put one there — `obtainPilot`
    /// had no callers outside the debug affordances — so every wake source would
    /// resolve to nothing, on every install, and the desk would sit there never
    /// being asked.
    ///
    /// Since 0056 this is also the **renewal** path, and renewal runs weekly
    /// rather than once per install. Two behaviours matter:
    ///
    /// - It only asks inside the renewal window (the last three days of the
    ///   key's life, plus per-install jitter), so an ordinary wake with a fresh
    ///   key costs nothing and makes no request.
    /// - A renewal that fails while the current key is **still valid** is
    ///   swallowed. That is what the desk's three-day overlap is for: an
    ///   unreachable desk on Sunday must not cost a review that the key in hand
    ///   can still write.
    ///
    /// It throws only when there is nothing usable left — which, after 0056, is
    /// a failed week rather than a template one.
    /// Since 0061 this is also where the **paid** path begins. Two rules govern
    /// the branch, and both are about freshness:
    ///
    /// - The proof is fetched from `Entitlement.currentJWS()` at the moment of
    ///   provisioning, never cached. `currentEntitlements` already accounts for
    ///   expiry, refunds and revocation, so a lapsed subscriber produces no JWS
    ///   and therefore no key — without this file knowing anything about what a
    ///   valid subscription looks like, which is not a judgement a device should
    ///   be making.
    /// - It is also what makes the invalidate-then-re-provision path correct
    ///   (0056): after a 401 clears the key, the *next* wake asks Apple again
    ///   rather than re-presenting the proof that was current when the dead key
    ///   was minted.
    ///
    /// The `else` branch is the pilot, and deleting it is how the pilot ends on
    /// the app side — exactly as deleting `issuePilotKey` ends it on the desk's.
    static func ensureProvisioned(token: String = pilotToken,
                                  session: URLSession = .shared,
                                  now: Date = Date()) async throws {
        guard ProvisionedKey.needsRenewal(now: now) else { return }
        do {
            if let jws = await Entitlement.currentJWS() {
                _ = try await ProvisionedKey.obtainEntitled(jws: jws, session: session, now: now)
            } else {
                _ = try await ProvisionedKey.obtainPilot(token: token, session: session, now: now)
            }
        } catch {
            guard ProvisionedKey.currentIfValid(now: now) == nil else {
                Log.review.notice(
                    "renewal failed, riding the overlap: \(String(describing: error), privacy: .public)")
                return
            }
            Log.review.error("no desk key: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    /// The pilot's shared secret, when the desk is configured to require one.
    /// Empty by default — `obtainPilot` then sends no header, which is what the
    /// deployed desk currently expects. A DEBUG override lets the Pilot Desk
    /// screen supply one without a rebuild.
    static var pilotToken: String {
        #if DEBUG
        KeychainItem.get("pilot.token") ?? ""
        #else
        ""
        #endif
    }
}
