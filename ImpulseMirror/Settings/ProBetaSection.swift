import SwiftUI
#if os(iOS)
import UserNotifications
#endif

/// The Pro beta gate's two Settings surfaces (0075).
///
/// `ProBetaSection` stands where the Subscription section stood: locked it is
/// a code-entry row (the app's only visible trace of the beta), active it is
/// 0069's `SubscriptionSettingsSection`, unchanged. `ProBetaDeveloperSection`
/// is the Developer group at the bottom of Settings — Release-visible for the
/// first time, because the whole point of the gate is testing production
/// builds, and a production build with no build stamp and no export is a
/// production build that cannot be tested.
///
/// Two different reads on purpose (see `ProBeta`): the subscription half keys
/// on `isActive` — an entitled device must always reach Manage / Cancel /
/// Restore (3.1.1), code or no code — while the developer half keys on
/// `isUnlocked`, because paying should not hand anyone the developer tools.
struct ProBetaSection: View {
    @State private var beta = ProBeta.shared
    @State private var code = ""
    @State private var wrong = false

    var body: some View {
        if beta.isActive {
            SubscriptionSettingsSection()
        } else {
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
        return "Weekly reviews and subscriptions are in a closed beta while we "
            + "test them end to end. Enter the code you were given to join. "
            + "Everything else — tracking, reflecting, your mirrors and your "
            + "journal — is already yours."
    }
}

/// The Developer group, gated on the latch alone. See the file doc comment.
struct ProBetaDeveloperSection: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx

    @State private var beta = ProBeta.shared
    @State private var exportItem: ProBetaExportItem?
    @State private var wroteNow = false
    #if DEBUG
    @State private var timing = ReflectionTiming.shared   // 0078 — the mode button
    #if os(iOS)
    /// Whether notifications are denied app-wide — the one state where the
    /// close toggle is a silent dead end, so the caption says so (0078
    /// review). Read once per appearance of the section.
    @State private var notificationsDenied = false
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
                // 0078 — the close-question toggle, a pure appendage: the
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
                            // sweeps any stale question left behind.
                            if on { Task { await CloseReflectNotice.requestAlertDelivery() } }
                            else { CloseReflectNotice.expireStaleQuestions() }
                        }))
                    Text("In Shortcuts: Automation, New. When the app is closed, "
                         + "run immediately. Choose \u{201C}Reflect After Closing\u{201D} "
                         + "and set it to the same app.")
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
                // 0066 — a debugging tool, not a user feature: users get no
                // bulk export and privacy.md no longer offers one. It sits
                // here rather than under Privacy so the section it lives in
                // is the thing that gates it, and near the end of the group
                // (2026-08-07) because it is the only row that leaves the app.
                // The flat app lock still covers it (0054): the JSON holds
                // every reflection in full.
                Button {
                    Task {
                        if AppLock.shared.isActive,
                           !(await BiometricLock.authenticate(reason: "Export your reflections")) {
                            return
                        }
                        if let url = ReflectionsExport.write(ctx: ctx) {
                            exportItem = ProBetaExportItem(url: url)
                        }
                    }
                } label: {
                    Label("Export your reflections", systemImage: "square.and.arrow.up")
                }
                // On a row, not the Section: modifiers directly on a `Section`
                // can fall outside what a `Form` recognises as its rows (the
                // same note as SubscriptionSettingsSection's).
                .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
                    ShareLink(item: item.url) {
                        Label("Share impulse-mirror-export.json", systemImage: "doc.text")
                    }
                    .padding()
                    .compatDetents([.medium])
                }
                // Last on purpose: the door out. Product surfaces stay while a
                // subscription is entitled (`isActive`); these rows go at once.
                Button("Lock Pro beta", role: .destructive) {
                    beta.lock()
                }
            }
        }
    }
}

private struct ProBetaExportItem: Identifiable {
    let id = UUID()
    let url: URL
}
