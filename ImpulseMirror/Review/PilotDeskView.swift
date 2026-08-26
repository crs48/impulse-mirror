#if DEBUG
import SwiftUI

/// The pilot desk screen (0053), DEBUG only: exercise the desk's key route —
/// obtain a pilot key, inspect what is cached, forget it — from a real
/// device, where a launch argument is not available.
///
/// Its second half retired with the card review (0080 swap): "generate this
/// week and open it" drove `WeeklyReviewCoordinator.generateIfDue` and the
/// wrapped cover, and nothing generates a weekly review any more. The key
/// plumbing (`ProvisionedKey`, the resolver, the breaker) stays live and
/// stays worth poking from a device, so the screen survives at half size.
struct PilotDeskView: View {
    /// Optional; only needed when the desk has `PILOT_TOKEN` configured. Kept in
    /// the Keychain like every other credential in this app, never UserDefaults.
    private static let tokenKey = "pilot.token"

    @State private var token = KeychainItem.get(tokenKey) ?? ""
    @State private var status: String?
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Desk", value: ProvisionedKey.deskBaseURL.host ?? "—")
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
                Text("The desk")
            } footer: {
                Text("Leave the token empty unless the desk has PILOT_TOKEN set. One key per week: asking again inside seven days returns the key you already have.")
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
}
#endif
