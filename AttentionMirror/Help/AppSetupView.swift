import SwiftUI

/// The one per-app setup surface (0031), reused by onboarding **and** the
/// add-app-later flow so they can't drift. Deliberately minimal: a single line
/// telling the user to add an automation and naming the action to use, plus an
/// "Open Shortcuts" shortcut.
///
/// `onDone` is the host's continue/dismiss — advance onboarding, or dismiss the sheet.
/// `onUntrack` (optional) renders a visible untrack row — the discoverable counterpart
/// to the row swipe in `TrackedAppsView`; hosts that can't untrack (onboarding) omit it.
struct AppSetupView: View {
    let target: Target
    var onDone: () -> Void
    var onUntrack: (() -> Void)? = nil

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    Text("In Shortcuts, add an automation for \(target.displayName): when it opens, run the “Reflect Before Opening (Per App)” action and select \(target.displayName) on it.")
                        .font(.system(.body, design: .rounded))
                } header: {
                    Text("Set up \(target.displayName)")
                } footer: {
                    Text("Prefer one automation for all your apps? Use “Reflect Before Opening (All Apps)” instead. It asks which app you opened each time.")
                }

                if let onUntrack {
                    Section {
                        Button(role: .destructive) { onUntrack() } label: {
                            Label("Remove \(target.displayName) mirror", systemImage: "minus.circle")
                        }
                    } footer: {
                        Text("Keeps your history. The app just stops appearing in your mirrors and in reflections; add it again anytime.")
                    }
                }
            }
            VStack(spacing: 10) {
                Button {
                    // Deep-links to Shortcuts' Automations tab (the safe, stable path;
                    // create-automation exists but is undocumented).
                    if let url = ShortcutsApp.automationsTab { openURL(url) }
                    onDone()
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)

                Button("Set up later") { onDone() }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .utilityGround()   // 0060 phase 4: the ground only; List structure stays
    }
}
