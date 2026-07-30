import Foundation

/// Which writer generates this week's review (0053).
///
/// The 0043 precedence, minus the tracks that have not landed:
/// **PCC (0039 Track B) → provisioned → template.** Only the last two exist
/// today, so this is a two-case decision with a comment where the third goes.
///
/// Cheap and synchronous on purpose. It inspects cached credentials and nothing
/// else — no network, no `await` — so `WeeklyReviewCoordinator`'s `writer`
/// parameter stays a plain value that a test can substitute. **Obtaining** a key
/// is a separate, explicit step (`ProvisionedKey.obtainPilot`); a resolver that
/// silently provisioned would turn every foreground into a desk request.
///
/// The `.byok` lab key is deliberately NOT consulted. A developer with a key
/// pasted into the Review Lab should not thereby change what the shipping
/// weekly-review path does — the lab is a lab, and a writer that switches based
/// on a debug screen's state is a debugging nightmare rather than a feature.
enum ReviewWriterResolver {
    /// The writer for a generation starting now.
    ///
    /// Falls back to `TemplateWriter` whenever there is no provisioned key —
    /// which is the correct answer, not a degraded one: the template quotes the
    /// digest verbatim and is the floor every model is measured against (0038).
    static func current(promptVersion: String = ReviewPrompt.current) -> ReviewWriter {
        guard let key = ProvisionedKey.current(),
              let model = ProvisionedKey.currentModel()
        else { return TemplateWriter() }

        return OpenRouterWriter.provisioned(
            key: key,
            modelId: model,
            systemPrompt: ReviewPrompt.text(version: promptVersion))
    }

    /// Whether a model writer is available right now — for status copy and the
    /// DEBUG affordances, so they can say "desk key present" without
    /// constructing a writer to find out.
    static var hasProvisionedKey: Bool {
        ProvisionedKey.current() != nil && ProvisionedKey.currentModel() != nil
    }

    /// Make sure a key exists before a generation decides which writer to use.
    ///
    /// **Without this the pilot cannot work at all.** `current()` reads a cached
    /// key and nothing in the shipping path ever put one there — `obtainPilot`
    /// had no callers outside the debug affordances — so every wake source would
    /// resolve to the template floor forever, on every install, and the desk
    /// would sit there never being asked. Found by running the thing end to end:
    /// the desk call succeeded in the debug path while the *real* path, racing
    /// alongside it, had already written a template week.
    ///
    /// Cheap when it matters: a cached key returns immediately with no network.
    /// A failure is deliberately swallowed — no key means the template floor,
    /// which is a complete, true review, not an error state (0038).
    static func ensureProvisioned(token: String = pilotToken) async {
        guard !hasProvisionedKey else { return }
        do {
            _ = try await ProvisionedKey.obtainPilot(token: token)
        } catch {
            Log.review.info("no desk key: \(String(describing: error), privacy: .public)")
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
