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
}
