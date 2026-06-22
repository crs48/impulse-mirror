import SwiftUI
import SwiftData

/// Central settings hub (0006 + a home for later toggles: check-ins, research,
/// privacy). Pro is a local toggle in the prototype.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var confirmingWipe = false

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

                Section("Journal") {
                    NavigationLink {
                        JournalsListView()
                    } label: { Label("Your journal entries", systemImage: "text.book.closed") }
                }

                Section("Privacy") {
                    NavigationLink {
                        ResearchSettingsView()
                    } label: { Label("Research & surveys", systemImage: "chart.bar.doc.horizontal") }
                    Button("Delete sensitive data", role: .destructive) { confirmingWipe = true }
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
            .confirmationDialog("Delete all data for apps marked Private / sensitive? This can't be undone.",
                                isPresented: $confirmingWipe, titleVisibility: .visible) {
                Button("Delete sensitive data", role: .destructive) { wipeSensitive() }
            }
        }
    }

    /// Panic wipe (0002): removes sensitive targets (cascade-deletes their attempts).
    private func wipeSensitive() {
        let sensitive = (try? ctx.fetch(FetchDescriptor<Target>(predicate: #Predicate { $0.isSensitive }))) ?? []
        for t in sensitive { ctx.delete(t) }
        try? ctx.save()
    }
}
