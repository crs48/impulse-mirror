import SwiftUI
import UIKit

/// A single setup step: a caption (which is also the screenshot's alt text) and
/// an optional bundled screenshot. Renders gracefully when no image asset exists
/// yet, so real device-captured screenshots can drop in later (0014). Captions
/// are never replaced by images — that keeps setup accessible.
struct SetupStepCard: View {
    let number: Int
    let caption: String
    var imageName: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)")
                    .font(.caption.bold())
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color(.tertiarySystemFill)))
                Text(caption).font(.system(.body, design: .rounded))
            }
            if let imageName, UIImage(named: imageName) != nil {
                Image(imageName)
                    .resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator)))
                    .accessibilityLabel(caption)
            }
        }
    }
}

/// The visual setup walkthrough, reused by onboarding and the add-app-later flow.
/// One automation **per app** (0024): the user adds the “Reflect Before Opening”
/// action and **sets its App field** to this app — that binding is how it knows which
/// app, with no run-time pop-up. (A parameterized phrase to pre-bake the app didn't
/// produce distinct actions on-device, so setting the field is the reliable path.)
struct SetupGuide: View {
    var appName: String = "your app"

    private var steps: [(String, String?)] {
        [
            ("In the Shortcuts app, open the Automation tab and tap +, then “New Automation”.", "setup_new_automation"),
            ("Choose “App”, set it to “Is Opened”, and pick \(appName).", "setup_choose_apps"),
            ("Turn on “Run Immediately” (so there's no banner), then Next.", "setup_run_immediately"),
            ("Add Action → search “Reflect Before Opening” and add it.", "setup_add_action"),
            ("Tap the action's “App” field and choose \(appName). This step matters — it's how the reflection knows it's \(appName), with no pop-up asking which app.", "setup_add_action"),
            ("Make sure “Ask Before Running” is OFF, then tap Done.", "setup_ask_off"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                SetupStepCard(number: i + 1, caption: step.0, imageName: step.1)
            }
        }
    }
}

/// The one per-app setup surface (0024), reused by onboarding **and** the
/// add-app-later flow so they can't drift: the guided steps, quick actions
/// (copy name, open Shortcuts), and a live "Test" section that flips to
/// "✓ working" the moment the app's automation fires for the first time.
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
                    Text("One-time setup for \(target.displayName)")
                        .font(.system(.headline, design: .rounded))
                    Text("iOS can't create this automation for us, so here are the exact steps. It takes about a minute.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("In the Shortcuts app") {
                    SetupGuide(appName: target.displayName)
                }
                Section {
                    Button {
                        UIPasteboard.general.string = target.displayName
                    } label: {
                        Label("Copy “\(target.displayName)”", systemImage: "doc.on.doc")
                    }
                    Button {
                        if let url = URL(string: "shortcuts://") { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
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

/// Honest note: Apple doesn't let apps create the automation or share it as a
/// one-tap install (0014) — only shortcuts can be shared, and our action is
/// already a single step.
struct OneTapSetupNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "info.circle")
            Text("Why isn't this one tap? Apple doesn't allow apps to create this automation for you, and automations can't be shared by a link — so this one-time setup is on you. It takes about a minute.")
                .font(.footnote)
        }
        .foregroundStyle(.secondary)
    }
}
