import SwiftUI

/// Settings hub: the tracked-apps screen, journal entries, and help
/// (replay the intro).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable private var personalization = Personalization.shared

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
                    Toggle("Personalize suggestions", isOn: $personalization.rankSuggestions)
                    Toggle("Show how often you pick each reason", isOn: $personalization.showCounts)
                        .disabled(!personalization.rankSuggestions)
                } header: {
                    Text("Suggestions")
                } footer: {
                    Text("Order each app's reasons by how often you pick them — and optionally show the count. Turn off to keep a fixed order.")
                }

                Section {
                    NavigationLink {
                        ProbeSettingsView()
                    } label: { Label("Little check-ins", systemImage: "sparkles") }
                } header: {
                    Text("Check-ins")
                } footer: {
                    Text("Quick, tap-only questions about your state — mood, energy, hydration — woven into reflections, a different one each time.")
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
                // 0024 — see the dialogue trees: prints every tree's Mermaid
                // diagram + any structural issues to the console, so nuanced trees
                // stay legible and well-formed as they grow.
                Section("Developer") {
                    // 0040 — the review quality lab: fixture digests through N
                    // models, rated blind against the template floor.
                    NavigationLink("Review Lab") { ModelLabView() }
                    // 0027 — walk any YAML tree interactively; hot-reloads on edit.
                    NavigationLink("Dialogue Playground") { DialoguePlayground() }
                    Button("Print dialogue trees") {
                        let issues = DialogueCatalog.issues()
                        print("📋 Dialogue catalog: \(DialogueCatalog.all.count) trees — " +
                              (issues.isEmpty ? "no issues" : "\(issues.count) issue(s)"))
                        issues.forEach { print("  ⚠️ \($0)") }
                        for tree in DialogueCatalog.all {
                            print("\n```mermaid\n\(tree.mermaid())\n```")
                        }
                    }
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
