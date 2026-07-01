import SwiftUI

/// The one per-app setup surface (0024), reused by onboarding **and** the
/// add-app-later flow so they can't drift. Deliberately minimal: a single line
/// telling the user to add an automation and naming the action to use, plus an
/// "Open Shortcuts" shortcut.
///
/// `onDone` is the host's continue/dismiss — advance onboarding, or dismiss the sheet.
struct AppSetupView: View {
    let target: Target
    var onDone: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    Text("In Shortcuts, add an automation for \(target.displayName): when it opens, run the “Reflect Before Opening” action and set its App to \(target.displayName).")
                        .font(.system(.body, design: .rounded))
                } header: {
                    Text("Set up \(target.displayName)")
                }
            }
            VStack(spacing: 10) {
                Button {
                    // Deep-links straight to Shortcuts' "New Automation" screen
                    // (there's no way to pre-fill it — Apple only exposes the view).
                    if let url = URL(string: "shortcuts://create-automation") { openURL(url) }
                    onDone()
                } label: {
                    Label("New automation in Shortcuts", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)

                Button("Set up later") { onDone() }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}
