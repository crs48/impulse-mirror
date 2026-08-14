import SwiftUI

/// Settings hub: the tracked-apps screen, the pause, and privacy.
///
/// Launch scope (0066) trimmed it to those: the Sites and Safari-extension rows
/// went with the web park, and the Journal section went so that each mirror is
/// the only door to its own entries.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx

    // Drives the export share sheet, which lives in the Developer section
    // (0066): users get no bulk export and privacy.md no longer promises one.
    #if DEBUG
    @State private var exportItem: ExportItem?
    #endif

    // 0035 — the same observable pause source the home screen uses.
    @State private var pause = PauseState.shared
    @State private var showPauseSheet = false
    // One disarm prompt at a time (0054 review, pass 2 residuals): rapid
    // flipping otherwise queues a Face ID prompt per flip.
    @State private var disarmInFlight = false

    #if DEBUG
    // Read back what the "Stamp Git Branch (Debug)" build phase wrote. A build
    // made outside a checkout (or with the phase missing) reads "unstamped".
    private static var gitStamp: String {
        let info = Bundle.main.infoDictionary
        guard let branch = info?["GitBranch"] as? String else { return "unstamped" }
        let hash = info?["GitHash"] as? String ?? "?"
        return "\(branch) @ \(hash)"
    }
    #endif

    var body: some View {
        NavigationStack {
            Form {
                // Two groups, two headers (Ananta, 2026-08-07): what your
                // mirrors do, and who can see them. No footers anywhere on this
                // screen any more: each explanation now lives on the screen its
                // row opens, so the hub is a list of doors.
                Section {
                    // Launch scope (0066): the Sites and Safari-extension rows
                    // are gone with the web park. Apps are the whole surface.
                    // No footer: "keeps your history" is said where removal
                    // actually happens (AppSetupView's remove button).
                    NavigationLink {
                        TrackedAppsView()
                    } label: { Label("Add a Mirror", systemImage: "square.grid.2x2") }

                    // 0035 — pause interceptions globally; same presets as the
                    // home toolbar.
                    if let until = pause.until {
                        Label("Paused \(PausePhrase.describe(until))", systemImage: "zzz")
                        Button("Resume reflections") { pause.resume() }
                    } else {
                        Button {
                            showPauseSheet = true
                        // The entry point keeps the app's name; the sheet it
                        // opens is titled "Pause Reflections" and carries the
                        // what-it-does sentence, so this row does not repeat it.
                        } label: { Label("Pause Attention Mirror", systemImage: "zzz") }
                        .sheet(isPresented: $showPauseSheet) {
                            PauseOptionsSheet { pause.pause($0) }
                        }
                    }
                } header: {
                    Text("Mirrors")
                }

                // 0066 — no Journal section: a mirror shows its own entries,
                // and that is the only way in.

                // 0069 — plan, price, renewal date, and the verbs: manage,
                // switch, restore, refund. The paywall's doc comment finally
                // stops lying about Settings being a door.
                SubscriptionSettingsSection()

                // 0052 — the consent screen. Named to match privacy.md, which
                // now points users here by name. 0054 — the flat app lock:
                // one switch instead of per-app sensitivity.
                Section {
                    Toggle(isOn: Binding(
                        get: { AppLock.shared.enabled },
                        set: { on in
                            if on {
                                AppLock.shared.enabled = true
                            } else {
                                // Turning the lock OFF is itself gated (0054
                                // review): otherwise anyone holding the unlocked
                                // phone could disarm it here, no Face ID asked.
                                guard !disarmInFlight else { return }
                                disarmInFlight = true
                                Task {
                                    defer { disarmInFlight = false }
                                    if await BiometricLock.authenticate(reason: "Turn off the app lock") {
                                        AppLock.shared.enabled = false
                                    } else {
                                        // Same-value store on purpose: the
                                        // mutation invalidates the view so the
                                        // switch snaps back to ON after a failed
                                        // or cancelled auth (pass 2).
                                        AppLock.shared.enabled = true
                                    }
                                }
                            }
                        })) {
                        // Says what it locks (Ananta, 2026-08-07): the lock
                        // covers the surfaces that SHOW your words and patterns
                        // (mirrors, journal, weekly review), never the app or
                        // the reflection prompt itself. "Lock with Face ID"
                        // read as locking everything.
                        Label("Require \(BiometricLock.uiName) to view your reflections", systemImage: "faceid")
                    }
                    // A device that cannot authenticate cannot arm the lock —
                    // authenticate() fails open there, which would make the
                    // switch pure decoration (0054 review, pass 2).
                    .disabled(!BiometricLock.isAvailable && !AppLock.shared.enabled)
                    NavigationLink {
                        DiagnosticsView()
                    } label: { Label("Diagnostics & Data", systemImage: "waveform.path.ecg") }
                } header: {
                    Text("Privacy")
                }
                // No footer (Ananta, 2026-08-07): the data-flow disclosure moved
                // to the top of DiagnosticsView, which is the screen it is
                // about. The toggle above now names its own scope, so nothing
                // here is left unexplained.

                // A plain mailto (Ananta, 2026-08-07). Deliberately not the
                // "Report a problem" flow in Diagnostics & Data: that one
                // prefills a public GitHub issue for bugs. This is a private
                // line for anything else, and it sends only what the user
                // types. `Link` rather than a Button so a device with no mail
                // client simply does nothing instead of appearing broken.
                Section {
                    Link(destination: URL(string: "mailto:hello@attentionmirror.app")!) {
                        Label("hello@attentionmirror.app", systemImage: "envelope")
                    }
                } header: {
                    Text("Feedback")
                }

                Section {
                    Text("Attention Mirror · prototype v0")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                #if DEBUG
                Section("Developer") {
                    // First in the group (2026-08-07): which code this install is
                    // running is what this section gets asked most, and it is the
                    // one row that is read rather than tapped. Branch + commit,
                    // stamped into Info.plist by the "Stamp Git Branch" build phase.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Build")
                        Text(Self.gitStamp)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    // 0040 — the review quality lab: fixture digests through N
                    // models, rated blind against the template floor.
                    NavigationLink("Review Lab") { ModelLabView() }
                    // 0053 — the end-to-end pilot run: desk key → real digest →
                    // OpenRouter → the deck, with the writer name surfaced.
                    NavigationLink("Pilot Desk") { PilotDeskView() }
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
                    // is the thing that gates it, and last in the group (2026-08-07)
                    // because it is the only row that leaves the app. The flat app
                    // lock still covers it (0054): the JSON holds every reflection
                    // in full.
                    Button {
                        Task {
                            if AppLock.shared.isActive,
                               !(await BiometricLock.authenticate(reason: "Export your reflections")) {
                                return
                            }
                            if let url = ReflectionsExport.write(ctx: ctx) { exportItem = ExportItem(url: url) }
                        }
                    } label: {
                        Label("Export your reflections", systemImage: "square.and.arrow.up")
                    }
                }
                #endif
            }
            .utilityGround()   // 0060 phase 4: the ground only; Form/List structure stays
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            #if DEBUG
            .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
                ShareLink(item: item.url) {
                    Label("Share attention-mirror-export.json", systemImage: "doc.text")
                }
                .padding()
                .compatDetents([.medium])
            }
            #endif
        }
    }
}

#if DEBUG
private struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}
#endif
