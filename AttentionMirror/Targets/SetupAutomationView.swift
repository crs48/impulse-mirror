import SwiftUI

/// Guided one-time Shortcuts setup for a target (0001's #1 product risk:
/// onboarding friction). There is no API to create the automation, so we show a
/// visual step guide (0014), deep-link into Shortcuts, verify by detecting that
/// the intent has fired, and offer troubleshooting when it doesn't.
struct SetupAutomationView: View {
    let target: Target

    @Environment(\.openURL) private var openURL
    @State private var fired = false

    var body: some View {
        List {
            Section {
                if fired {
                    Label("Working — the reflection fired for \(target.displayName).",
                          systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Not set up yet", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }

            Section("One-time setup") {
                SetupGuide(appName: target.displayName)
                    .padding(.vertical, 4)
            }

            Section {
                Button {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                }
            } footer: {
                Text("After you finish, open \(target.displayName) once. This screen will switch to “Working” when the reflection fires.")
            }

            Section {
                NavigationLink {
                    TroubleshooterView(target: target)
                } label: {
                    Label("Not working? Troubleshoot", systemImage: "wrench.and.screwdriver")
                }
            }

            Section { OneTapSetupNote() }
        }
        .navigationTitle("Set up \(target.displayName)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .refreshable { refresh() }
    }

    private func refresh() {
        // Quick mode (0013) uses one multi-app automation → accept "any reflection fired".
        fired = AutomationVerification.hasFired(targetId: target.id)
            || AutomationVerification.hasAnyFired()
    }
}
