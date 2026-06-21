import SwiftUI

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

/// The visual setup walkthrough, reused by the setup screen and onboarding.
/// Default is the **per-app** flow, where the automation passes the app to us so
/// it's detected automatically — no choosing in the moment. `multiApp: true` is the
/// quicker "all apps in one automation" alternative (0013), which asks once which
/// app you opened.
struct SetupGuide: View {
    var appName: String = "your app"
    var multiApp: Bool = false

    private var steps: [(String, String?)] {
        if multiApp {
            return [
                ("In the Shortcuts app, open the Automation tab and tap +, then “New Automation”.", "setup_new_automation"),
                ("Choose “App”, then tap Choose and select all the apps you want — in one automation.", "setup_choose_apps"),
                ("Set it to “Is Opened”, then tap Next.", "setup_is_opened"),
                ("Turn on “Run Immediately” (so there's no banner), then Next.", "setup_run_immediately"),
                ("Add Action → search “Reflect Before Opening” and add it.", "setup_add_action"),
                ("Make sure “Ask Before Running” is OFF, then tap Done.", "setup_ask_off"),
            ]
        } else {
            return [
                ("In the Shortcuts app, open the Automation tab and tap +, then “New Automation”.", "setup_new_automation"),
                ("Choose “App”, set it to “Is Opened”, and pick \(appName).", "setup_choose_apps"),
                ("Turn on “Run Immediately” (so there's no banner), then Next.", "setup_run_immediately"),
                ("Add Action → search “Reflect Before Opening” and add it.", "setup_add_action"),
                ("Set that action's App to \(appName) — this is how it knows which app, automatically.", "setup_add_action"),
                ("Make sure “Ask Before Running” is OFF, then tap Done.", "setup_ask_off"),
            ]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                SetupStepCard(number: i + 1, caption: step.0, imageName: step.1)
            }
        }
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
