import SwiftUI

/// The Pro beta gate's two Settings surfaces (0075).
///
/// `ProBetaSection` stands where the paid section stands: locked it is a
/// code-entry row (the app's only visible trace of the beta), active it is
/// the Studies section (0083 WP9 — `StudiesSettingsSection` replaced 0069's
/// `SubscriptionSettingsSection` when studies replaced the subscription;
/// WP10 deleted the old section with the subscription products).
/// `ProBetaDeveloperSection` is the Developer group at the bottom of
/// Settings — Release-visible for the first time, because the whole point of
/// the gate is testing production builds, and a production build with no
/// build stamp and no export is a production build that cannot be tested.
///
/// Two different reads on purpose (see `ProBeta`): the studies half keys on
/// `isActive` — a device that owns a study must always reach it and the
/// Restore row (3.1.1, consumable reading), code or no code — while the
/// developer half keys on `isUnlocked`, because paying should not hand
/// anyone the developer tools.
struct ProBetaSection: View {
    @State private var beta = ProBeta.shared
    @State private var code = ""
    @State private var wrong = false
    @State private var restoring = false
    /// Set after a restore attempt. Also what re-runs `body` so a successful
    /// restore lands on the Studies section at once: `ProBeta.isActive`'s
    /// ownership half is a plain closure over the store, not observed state.
    @State private var restoreNote: String?

    var body: some View {
        if beta.isActive {
            StudiesSettingsSection()
        } else {
            Section {
                SecureField("Access code", text: $code)
                    .noAutocapitalization()
                    .onSubmit(attempt)
                Button("Unlock") { attempt() }
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
                // The restorer's door (WP10): a reinstalled device that owns
                // a study must reach it WITHOUT the code — the 0075 override
                // used to arrive through StoreKit's entitlement query on its
                // own, but a consumable's recovery has to be asked for.
                Button {
                    Task { await restore() }
                } label: {
                    Label(restoring ? "Restoring\u{2026}" : "Restore a purchase",
                          systemImage: "arrow.clockwise")
                }
                .disabled(restoring)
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

    private func restore() async {
        guard !restoring else { return }
        restoring = true
        defer { restoring = false }
        let found = await StudyPurchase.restore(history: StudyStore.shared)
        restoreNote = found ? "found" : "missing"
    }

    private var footerCopy: String {
        if beta.lockedUntil.map({ $0 > Date() }) == true {
            return "Too many tries. Wait a minute, then try again."
        }
        if wrong {
            return "That code didn't match."
        }
        if restoreNote == "missing" {
            return "We couldn't find a study purchase on this Apple Account. "
                + "Week studies are in a closed beta; enter the code you were "
                + "given to join."
        }
        return "Week studies are in a closed beta while we test them end to "
            + "end. Enter the code you were given to join, or restore a study "
            + "you already bought. Until then you can browse the sample report "
            + "and try the mirror."
    }
}

/// The Developer group, gated on the latch alone. See the file doc comment.
struct ProBetaDeveloperSection: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx

    @State private var beta = ProBeta.shared
    @State private var exportItem: ProBetaExportItem?
    @State private var wroteNow = false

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
                // 0075, re-aimed at studies — an immediate wake: the same
                // guarded sequence every other source runs (so it inherits the
                // study state machine, the receipt, and phase A's idempotency —
                // it cannot double-ask the desk), just without waiting for the
                // next foreground transition. `.debug` so the run log says a
                // person asked.
                Button(wroteNow ? "Attempted — see Diagnostics & Data" : "Run the study wake now") {
                    Task {
                        await WeeklyReviewWake.run(ctx: ctx, source: .debug)
                        wroteNow = true
                    }
                }
                .disabled(wroteNow)
                #if DEBUG
                // (The Review Lab is gone — deleted with the card deck, 0080
                // swap; the TypeScript bench in lab/ is the prompt tool now.)
                // 0053 — the desk key route, pokeable from a device. Lab
                // machinery since the 0080 swap: no shipping path mints a
                // weekly key, but the route and its tests stay.
                NavigationLink("Pilot Desk") { PilotDeskView() }
                // 0083 WP7 — the study report rendered from the frozen
                // goldens, reachable without a real study. DEBUG only: it
                // reads the repo's fixtures via #filePath.
                NavigationLink("Report Lab") { ReportLabView() }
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
                // can fall outside what a `Form` recognises as its rows.
                .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
                    ShareLink(item: item.url) {
                        Label("Share impulse-mirror-export.json", systemImage: "doc.text")
                    }
                    .padding()
                    .compatDetents([.medium])
                }
                // Last on purpose: the door out. Product surfaces stay while
                // this device owns a study (`isActive`); these rows go at once.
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
