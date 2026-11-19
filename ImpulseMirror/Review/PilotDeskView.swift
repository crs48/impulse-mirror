#if DEBUG
import SwiftUI

/// The pilot desk screen (0053), DEBUG only: run the whole end-to-end weekly
/// review — obtain a desk key, generate the closed week with the resolved
/// writer, open the deck — from a real device, where a launch argument is not
/// available.
///
/// The screen exists because the thing being tested is invisible on success.
/// `WeeklyReviewCoordinator.attempt` falls back to the offline template when a
/// model call fails, so a broken key produces a polished review and no error.
/// Everything here is in service of one question: **who actually wrote it?**
struct PilotDeskView: View {
    /// Optional; only needed when the desk has `PILOT_TOKEN` configured. Kept in
    /// the Keychain like every other credential in this app, never UserDefaults.
    private static let tokenKey = "pilot.token"

    @State private var token = KeychainItem.get(tokenKey) ?? ""
    @State private var status: String?
    @State private var isWorking = false
    @State private var lastWriter: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Desk", value: ProvisionedKey.deskBaseURL?.host ?? "Not configured")
                LabeledContent("Pilot id", value: String(ProvisionedKey.pilotId().prefix(8)) + "…")
                LabeledContent("Key cached",
                               value: ReviewWriterResolver.hasProvisionedKey ? "yes" : "no")
                LabeledContent("Model", value: ProvisionedKey.currentModel() ?? "—")
            } header: {
                Text("State")
            } footer: {
                Text("The pilot id is minted once and kept in the Keychain. It goes to the pilot route and nowhere else — never with a research contribution.")
            }

            Section {
                SecureField("Pilot token (optional)", text: $token)
                    .noAutocapitalization()
                    .onChange(of: token) { _, new in
                        new.isEmpty ? KeychainItem.delete(Self.tokenKey)
                                    : KeychainItem.set(new, for: Self.tokenKey)
                    }
                Button("Get a desk key") { Task { await getKey() } }
                    .disabled(isWorking)
            } header: {
                Text("Step 1 — the desk")
            } footer: {
                Text("Leave the token empty unless the desk has PILOT_TOKEN set. One key per week: asking again inside seven days returns the key you already have.")
            }

            Section {
                Button("Generate this week and open it") { Task { await generate() } }
                    .disabled(isWorking)
                if let lastWriter {
                    LabeledContent("Written by", value: lastWriter)
                        .foregroundStyle(lastWriter == "template" ? .orange : .primary)
                }
            } header: {
                Text("Step 2 — the review")
            } footer: {
                Text("\"Written by\" is the assertion: a model id means the end-to-end path ran. \"template\" means the model call failed and the offline floor stood in — the review still looks finished, which is exactly why this row exists.")
            }

            if let status {
                Section("Last result") {
                    Text(status).font(.footnote.monospaced())
                }
            }

            Section {
                Button("Forget the cached key", role: .destructive) {
                    ProvisionedKey.clear()
                    status = "cleared — the next generation uses the template floor"
                }
            } footer: {
                Text("Clears the key and model, not the pilot id. The next \"Get a desk key\" re-provisions with the same id, so the weekly rule still applies.")
            }
        }
        .navigationTitle("Pilot Desk")
        .inlineNavigationTitle()
    }

    private func getKey() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let grant = try await ProvisionedKey.obtainPilot(token: token)
            status = "key obtained · model \(grant.model)"
        } catch ReviewError.missingKey {
            status = "desk says no: PILOT_MODE is off (404)"
        } catch {
            status = "failed: \(error)"
        }
    }

    private func generate() async {
        isWorking = true
        defer { isWorking = false }
        // Discard the latch AND the stored week, so this genuinely regenerates.
        // Forgetting only the latch leaves an already-written week in place and
        // `generateIfDue` returns nil — which reads as "broken" when it is the
        // store working as designed.
        WeeklyReviewCoordinator.forgetClosedWeek()
        let writer = ReviewWriterResolver.current()
        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: AppDatabase.shared.context, writer: writer)
        lastWriter = stored?.writer
        if let stored {
            status = "week \(stored.weekEnding) written by \(stored.writer)"
            WrappedReviewRouter.shared.present(stored)
        } else {
            // Below the evidence floor, no reaches, or a retryable failure —
            // all of which are silence by design (0038/0050).
            status = "nothing written (below floor, empty week, or retryable failure)"
        }
    }
}
#endif
