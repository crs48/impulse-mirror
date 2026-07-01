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
                    Button {
                        if let url = URL(string: "shortcuts://") { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                } header: {
                    Text("Set up \(target.displayName)")
                }
            }
            Button(action: onDone) {
                Text("Done")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
    }
}
