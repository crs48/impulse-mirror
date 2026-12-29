import SwiftUI
#if os(iOS)
import UserNotifications
#endif

/// The Pro beta gate's two Settings surfaces (0075, hidden for the free
/// launch by 0086).
///
/// `ProBetaSection` is the door: locked *and offered* it is a code-entry row.
/// Since 0086 a build whose `PRO_BETA_CODE_HASH` is blank is not offered the
/// beta at all — no code could open it, so no code-entry row renders, and the
/// free app carries no visible trace of the weekly review. Once unlocked the
/// section renders nothing; the Developer group at the bottom of Settings
/// (`ProBetaDeveloperSection`) is the only trace, Release-visible (0075)
/// because the whole point of the gate is testing production builds, though
/// with a blank hash no Release device can ever unlock it.
///
/// Until 2026-09-16 the unlocked state rendered a Subscription section here.
/// Payments were removed from the app that day; there is nothing to manage.
struct ProBetaSection: View {
    @State private var beta = ProBeta.shared
    @State private var code = ""
    @State private var wrong = false

    var body: some View {
        if !beta.isActive && ProBeta.isOffered {
            Section {
                SecureField("Access code", text: $code)
                    .noAutocapitalization()
                    .onSubmit(attempt)
                Button("Unlock") { attempt() }
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Pro beta")
            } footer: {
                Text(footerCopy)
            }
        }
        // Active, or not offered: nothing. Unlocked devices have the
        // Developer group; the free app has no door.
    }

    private func attempt() {
        wrong = !beta.unlock(code: code)
        if !wrong { code = "" }
    }

    private var footerCopy: String {
        if beta.lockedUntil.map({ $0 > Date() }) == true {
            return "Too many tries. Wait a minute, then try again."
        }
        if wrong {
            return "That code didn't match."
        }
        return "Weekly reviews are in a closed beta while we test them end to "
            + "end. Enter the code you were given to join. Everything else — "
            + "tracking, reflecting, your mirrors and your journal — is already "
            + "yours."
    }
}

/// The Developer group, gated on the latch alone. See the file doc comment.
struct ProBetaDeveloperSection: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx

    @State private var beta = ProBeta.shared
    @State private var wroteNow = false
    #if DEBUG
    @State private var timing = ReflectionTiming.shared   // 0087 — the mode button
    #if os(iOS)
    /// Whether notifications are denied app-wide — the one state where the
    /// close toggle is a silent dead end, so the caption says so (0087
    /// review). Read once per appearance of the section.
    @State private var notificationsDenied = false

    /// The second automation, in the steps of this device's Shortcuts (0094).
    private var closeAutomationSetup: String {
        switch ShortcutsVersion.current {
        case .iOS26:
            "In Shortcuts: Automation, New. When the app is closed, "
            + "run immediately. Choose \u{201C}Reflect After Closing\u{201D} "
            + "and set it to the same app."
        case .iOS27:
            "In Shortcuts: +, Edit if you see it, Automation, App. Set the app, "
            + "then change Opened to Closed. Choose "
            + "\u{201C}Reflect After Closing\u{201D} and set it to the same app."
        }
    }
    #endif
    #endif

    // Read back what the "Stamp Git Branch" build phase wrote (Release too,
    // since 0075 — the production verification reads this row). A build made
    // outside a checkout, or with the phase missing, reads "unstamped".
    private static var gitStamp: String {
        let info = Bundle.main.infoDictionary
        guard let branch = info?["GitBranch"] as? String else { return "unstamped" }
        let hash = info?["GitHash"] as? String ?? "?"
        return "\(branch) @ \(hash)"
    }

    var body: some View {
        if beta.isUnlocked {
            Section("Developer") {
                // First in the group (2026-08-07): which code this install is
                // running is what this section gets asked most, and it is the
                // one row that is read rather than tapped.
                VStack(alignment: .leading, spacing: 2) {
                    Text("Build")
                    Text(Self.gitStamp)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                }
                // 0075 — an immediate wake, for the first production week: the
                // same guarded sequence every other source runs (so it inherits
                // the ledger, the receipt, and the once-per-week latch — it
                // cannot regenerate a written week), just without waiting for
                // the next foreground transition. `.debug` so the run log says
                // a person asked.
                Button(wroteNow ? "Attempted — see Diagnostics & Data" : "Write this week now") {
                    Task {
                        await WeeklyReviewWake.run(ctx: ctx, source: .debug)
                        wroteNow = true
                    }
                }
                .disabled(wroteNow)
                #if DEBUG
                // 0040 — the review quality lab: fixture digests through N
                // models, rated blind against the template floor. DEBUG only:
                // it and the Pilot Desk lean on DebugOverride and the BYOK
                // key, which are compiled out of Release on purpose.
                NavigationLink("Review Lab") { ModelLabView() }
                // 0053 — the end-to-end pilot run: desk key → real digest →
                // OpenRouter → the deck, with the writer name surfaced.
                NavigationLink("Pilot Desk") { PilotDeskView() }
                // 0087 — the close-question toggle, a pure appendage: the
                // intercept behaves exactly as shipped either way, and this
                // adds a notification question after the app closes. Needs
                // the second automation, which the caption teaches. iOS only:
                // the Mac has no Is Closed automation and no close-side
                // delivery, so the toggle would promise something that can
                // never arrive (`afterClosingEnabled` is hard-false off iOS
                // for the same reason).
                #if os(iOS)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Reflect after closing (prototype)", isOn: Binding(
                        get: { timing.afterClosing },
                        set: { on in
                            timing.afterClosing = on
                            // Turning the mode on IS the consent moment: ask
                            // for banner delivery right here, at most once
                            // ever (the ask-latch), while the user is opting
                            // into a notification feature. Toggling off
                            // clears EVERY outstanding question, whatever
                            // its age — with the mode off no sweep runs
                            // again, so anything spared here is immortal
                            // (0087 review pass 4).
                            if on { Task { await CloseReflectNotice.requestAlertDelivery() } }
                            else { CloseReflectNotice.clearAllQuestions() }
                        }))
                    Text(closeAutomationSetup)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    // The close automation's only footprint: background
                    // intent, quiet delivery — this row is how a device test
                    // sees that it fired at all. Reread on every render;
                    // reopening Settings refreshes it.
                    Text("Close automation: \(CloseReflectDiagnostics.describe()).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let tap = CloseReflectDiagnostics.describeTap() {
                        Text("Last tap: \(tap).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if notificationsDenied {
                        Text("Notifications are off for Impulse Mirror in "
                             + "iOS Settings, so questions cannot arrive.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .task {
                    notificationsDenied = await UNUserNotificationCenter.current()
                        .notificationSettings().authorizationStatus == .denied
                }
                #endif
                #endif
                #if os(iOS)
                // 0072 — replay first-run onboarding on demand. The gate is
                // read once at launch, so this clears the flag AND asks the
                // root to re-present; the flag alone would only take effect
                // on the next cold start. Dismissing Settings first is not
                // cosmetic: the root swaps underneath this sheet, and
                // leaving it up would hide the flow it just started.
                Button("Replay Onboarding") {
                    OnboardingProgress.shared.restart()
                    dismiss()
                    OnboardingPresenter.shared.present()
                }
                #endif
                // 0086 — the export row moved OUT of this group and into the
                // Privacy section, always visible: a user feature, not a
                // developer tool. Nothing developer-only replaces it here.
                // Last on purpose: the door out. Product surfaces and these
                // rows go at once.
                Button("Lock Pro beta", role: .destructive) {
                    beta.lock()
                }
            }
        }
    }
}

