import SwiftUI

/// Settings hub: the tracked-apps screen, journal entries, and help
/// (replay the intro).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx

    // The export lives here rather than on the home screen: it is a rare,
    // deliberate act, and the Privacy footer already described it as one of the
    // things the app lock covers.
    @State private var exportItem: ExportItem?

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
                Section {
                    NavigationLink {
                        TrackedAppsView()
                    } label: { Label("Apps", systemImage: "square.grid.2x2") }
                    NavigationLink {
                        TrackedSitesView()
                    } label: { Label("Sites", systemImage: "globe") }
                    NavigationLink {
                        SafariSetupView()
                    } label: { Label("Safari extension setup", systemImage: "puzzlepiece.extension") }
                } header: {
                    Text("Mirrors")
                } footer: {
                    Text("A mirror asks why you are reaching, then shows you the pattern. Removing one keeps its history.")
                }

                // 0035 — pause interceptions globally; same presets as the home toolbar.
                Section {
                    if let until = pause.until {
                        Label("Paused \(PausePhrase.describe(until))", systemImage: "zzz")
                        Button("Resume reflections") { pause.resume() }
                    } else {
                        Button {
                            showPauseSheet = true
                        } label: { Label("Pause Attention Mirror", systemImage: "zzz") }
                        .sheet(isPresented: $showPauseSheet) {
                            PauseOptionsSheet { pause.pause($0) }
                        }
                    }
                } header: {
                    Text("Pause")
                } footer: {
                    Text(PausePhrase.stillCountedNote)
                }

                Section("Journal") {
                    NavigationLink {
                        JournalsListView()
                    } label: { Label("Your journal entries", systemImage: "text.book.closed") }
                }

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
                        Label("Lock with \(BiometricLock.uiName)", systemImage: "faceid")
                    }
                    // A device that cannot authenticate cannot arm the lock —
                    // authenticate() fails open there, which would make the
                    // switch pure decoration (0054 review, pass 2).
                    .disabled(!BiometricLock.isAvailable && !AppLock.shared.enabled)
                    NavigationLink {
                        DiagnosticsView()
                    } label: { Label("Diagnostics & Data", systemImage: "waveform.path.ecg") }
                    Button {
                        // The flat app lock covers the export too (0054): the JSON
                        // holds every reflection in full.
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
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Your reaches, reasons and times are stored on this device. Locking puts your mirrors, journal, weekly review, and export behind \(BiometricLock.uiName). Below, what the app sends and what it never sends. Crash reports and usage counts are on; contributing to research is off until you turn it on. When the AI writes your weekly review, that week's reasons go to the AI provider.")
                }

                Section {
                    Text("Attention Mirror · prototype v0")
                        .font(.amFootnote).foregroundStyle(Tokens.textSecondary)
                }

                #if DEBUG
                Section("Developer") {
                    // 0040 — the review quality lab: fixture digests through N
                    // models, rated blind against the template floor.
                    NavigationLink("Review Lab") { ModelLabView() }
                    // 0053 — the end-to-end pilot run: desk key → real digest →
                    // OpenRouter → the deck, with the writer name surfaced.
                    NavigationLink("Pilot Desk") { PilotDeskView() }
                    // Which code this install is running: branch + commit, stamped
                    // into Info.plist by the "Stamp Git Branch" build phase.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Build")
                        Text(Self.gitStamp)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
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
            .sheet(item: $exportItem, onDismiss: { ReflectionsExport.cleanup() }) { item in
                ShareLink(item: item.url) {
                    Label("Share attention-mirror-export.json", systemImage: "doc.text")
                }
                .padding()
                .compatDetents([.medium])
            }
        }
    }
}

private struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}
