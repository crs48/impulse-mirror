import SwiftUI

/// Central settings hub (0006 + a home for later toggles: check-ins, research,
/// privacy). Pro is a local toggle in the prototype.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var ent = Entitlements.shared
    @State private var showingPaywall = false
    @State private var showingShare = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Label("Status", systemImage: ent.isPro ? "checkmark.seal.fill" : "lock")
                        Spacer()
                        Text(ent.isPro ? "Pro" : "Free").foregroundStyle(.secondary)
                    }
                    if ent.isPro {
                        Button("Preview the free tier") { ent.simulateFreeTier() }
                    } else {
                        Button("Unlock Pro") { showingPaywall = true }
                        Button("Restore purchases") { ent.simulatePurchase() }
                    }
                } header: {
                    Text("Subscription")
                } footer: {
                    Text("Real billing (RevenueCat) is deferred — this toggle simulates Pro so the gated experience is testable.")
                }

                Section {
                    Button {
                        showingShare = true
                    } label: { Label("My attention archetype", systemImage: "person.crop.square.badge.camera") }
                } header: {
                    Text("Share")
                } footer: {
                    Text("A playful card from your patterns — generated on device, sensitive apps excluded.")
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
            .sheet(isPresented: $showingPaywall) { PaywallView() }
            .sheet(isPresented: $showingShare) { ArchetypeShareView() }
        }
    }
}
