import SwiftUI
import UIKit

/// The one per-app setup surface (0024), reused by onboarding **and** the
/// add-app-later flow so they can't drift. Deliberately minimal: a single line
/// telling the user to add an automation and naming the action to use, an
/// "Open Shortcuts" shortcut, and a live "Test" section that flips to "✓ working"
/// the moment the app's automation fires for the first time.
///
/// `onDone` is the host's continue/dismiss. The primary button reads "Done" once a
/// fire is detected, "I'll test it later" before then — either way the host decides
/// what "done" means (advance onboarding, or dismiss the sheet).
struct AppSetupView: View {
    let target: Target
    var onDone: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var fired = false

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    Text("In Shortcuts, add an automation for \(target.displayName): when it opens, run the “Reflect Before Opening” action and set its App to \(target.displayName).")
                        .font(.system(.body, design: .rounded))
                    Button {
                        if let url = URL(string: "shortcuts://") { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                    Button {
                        UIPasteboard.general.string = target.displayName
                    } label: {
                        Label("Copy “\(target.displayName)”", systemImage: "doc.on.doc")
                    }
                } header: {
                    Text("Set up \(target.displayName)")
                }

                Section("Test it") {
                    if fired {
                        Label("Working — a reflection fired for \(target.displayName).", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        Text("Open \(target.displayName) from your Home Screen. Attention Mirror should pop up and ask why you're opening it — answer, then come back here.")
                            .font(.footnote).foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Waiting for your first reflection…")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("It worked — I see it") { checkFired() }
                            .font(.subheadline)
                    }
                }
            }
            Button(action: onDone) {
                Text(fired ? "Done" : "I'll test it later")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
        .onAppear { checkFired() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkFired() }
        }
    }

    private func checkFired() {
        if AutomationVerification.hasFired(targetId: target.id) { fired = true }
    }
}
