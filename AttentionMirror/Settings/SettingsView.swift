import SwiftUI

/// Settings hub: the tracked-apps screen, journal entries, and help
/// (replay the intro).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable private var personalization = Personalization.shared
    @Bindable private var introspection = IntrospectionSettings.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        TrackedAppsView()
                    } label: { Label("Apps you track", systemImage: "square.grid.2x2") }
                } header: {
                    Text("Tracking")
                } footer: {
                    Text("Choose which apps the picker offers and the mirror charts. Untracking keeps your history.")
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
                    Toggle("AI-guided reflection", isOn: $introspection.aiGuided)
                } header: {
                    Text("Reflection")
                } footer: {
                    Text("On supported devices, Apple Intelligence helps you reflect a little deeper — entirely on your device. Off (or where it's unavailable), a built-in guided flow does the same. Either way you can always open the app, take a breather, or put it down.")
                }

                Section("Journal") {
                    NavigationLink {
                        JournalsListView()
                    } label: { Label("Your journal entries", systemImage: "text.book.closed") }
                }

                Section("Help") {
                    Button("Replay the intro") {
                        OnboardingState.shared.restart()
                        dismiss()
                    }
                }

                Section {
                    Text("Attention Mirror · prototype v0")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
