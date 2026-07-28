import SwiftUI

/// Settings hub: the tracked-apps screen, journal entries, and help
/// (replay the intro).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    // 0035 — the same observable pause source the home screen uses.
    @State private var pause = PauseState.shared
    @State private var showPauseSheet = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        TrackedAppsView()
                    } label: { Label("Apps you track", systemImage: "square.grid.2x2") }
                    NavigationLink {
                        TrackedSitesView()
                    } label: { Label("Sites you track", systemImage: "globe") }
                    NavigationLink {
                        SafariSetupView()
                    } label: { Label("Safari extension setup", systemImage: "puzzlepiece.extension") }
                } header: {
                    Text("Tracking")
                } footer: {
                    Text("Choose which apps and websites prompt a reflection. Untracking keeps your history.")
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
                // now points users here by name.
                Section {
                    NavigationLink {
                        DiagnosticsView()
                    } label: { Label("Diagnostics & Data", systemImage: "waveform.path.ecg") }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("What the app sends, and what it never sends. Crash reports and usage counts are on; contributing to research is off until you turn it on.")
                }

                Section {
                    Text("Attention Mirror · prototype v0")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                #if DEBUG
                Section("Developer") {
                    // 0040 — the review quality lab: fixture digests through N
                    // models, rated blind against the template floor.
                    NavigationLink("Review Lab") { ModelLabView() }
                    // 0053 — the end-to-end pilot run: desk key → real digest →
                    // OpenRouter → the deck, with the writer name surfaced.
                    NavigationLink("Pilot Desk") { PilotDeskView() }
                }
                #endif
            }
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
