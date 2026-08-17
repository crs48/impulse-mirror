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
                    Text("In Shortcuts, add an automation for \(target.displayName): when it opens, run the “Reflect Before Opening” action and select \(target.displayName) on it.")
                        .font(.system(.body, design: .rounded))
                } header: {
                    Text("Set up \(target.displayName)")
                }

                if let onUntrack {
                    Section {
                        Button(role: .destructive) { onUntrack() } label: {
                            Label("Remove \(target.displayName) Mirror", systemImage: "minus.circle")
                        }
                    } footer: {
                        // 0072 — kept in step with the mirror's own removal
                        // confirm, which is the other door to this act. Two
                        // surfaces for one act is fine; two accounts of what it
                        // does is not. "Stops asking" is now literally true on
                        // every seam, where before this only meant the app left
                        // the Shortcuts App-field picker.
                        Text("\(target.displayName) stops asking before it opens, and it leaves your home screen. Your history is kept. Add the mirror back anytime to see it.")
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
