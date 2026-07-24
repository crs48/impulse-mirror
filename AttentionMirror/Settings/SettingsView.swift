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

                Section {
                    NavigationLink {
                        HarnessSettingsView()
                    } label: { Label("Pull-out harness", systemImage: "figure.climbing") }
                } footer: {
                    Text("Set a timer when you open an app, and get a gentle nudge to come up for air. Off until you turn it on.")
                }

                // 0035 — pause interceptions globally; same presets as the zzz
                // buttons in the chat header and home toolbar.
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

                Section {
                    Text("Attention Mirror · prototype v0")
                        .font(.footnote).foregroundStyle(.secondary)
                }

            }
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
