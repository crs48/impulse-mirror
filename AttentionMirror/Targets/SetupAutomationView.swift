import SwiftUI

/// Guided one-time Shortcuts setup for a target (0001's #1 product risk:
/// onboarding friction). There is no API to create the automation, so we
/// explain the steps, deep-link into Shortcuts, and verify by detecting that the
/// intent has fired at least once.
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
                step(1, "Open the Shortcuts app and go to the Automation tab.")
                step(2, "Tap +, then “New Automation”.")
                step(3, "Choose “App”, set it to “Is Opened”, and pick \(target.displayName).")
                step(4, "Tap “Run Immediately”, then Next.")
                step(5, "Add Action → search “Reflect Before Opening” and add it.")
                step(6, "Set that action’s App parameter to \(target.displayName).")
                step(7, "Turn “Ask Before Running” OFF, then Done.")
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
        }
        .navigationTitle("Set up \(target.displayName)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .refreshable { refresh() }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color(.tertiarySystemFill)))
            Text(text)
        }
    }

    private func refresh() {
        fired = AutomationVerification.hasFired(targetId: target.id)
    }
}
