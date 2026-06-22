import SwiftUI
import SwiftData

/// Central settings hub (0006 + a home for later toggles: check-ins, research,
/// privacy). Pro is a local toggle in the prototype.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var ent = Entitlements.shared
    @State private var showingPaywall = false
    @State private var showingShare = false
    @State private var confirmingWipe = false
    @State private var checkins = CheckInSettings.shared
    @Query private var checkInResponses: [CheckInResponse]

    private var skipRate: Int {
        guard !checkInResponses.isEmpty else { return 0 }
        let skipped = checkInResponses.filter { $0.status == "skipped" || $0.status == "ignored" }.count
        return Int(Double(skipped) / Double(checkInResponses.count) * 100)
    }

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
                        Button("Simulate Pro lapse (read-only)") { ent.simulateLapse() }
                    } else {
                        if ent.proLapsed {
                            Text("Lapsed — your data is read-only, never deleted.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("Unlock Pro") { showingPaywall = true }
                        Button("Restore purchases") { ent.simulatePurchase() }
                    }
                } header: {
                    Text("Subscription")
                } footer: {
                    Text("Real billing (RevenueCat) is deferred — this toggle simulates Pro so the gated experience is testable.")
                }

                Section {
                    Toggle("Mid-session check-ins", isOn: Binding(
                        get: { checkins.enabled },
                        set: { on in
                            checkins.enabled = on
                            if on { Task { _ = await CheckInScheduler.requestAuthorization() } }
                        }))
                    if checkins.enabled {
                        Stepper("Every \(checkins.cadenceMinutes) min", value: $checkins.cadenceMinutes, in: 15...120, step: 15)
                        Toggle("Pause check-ins", isOn: $checkins.paused)
                        Toggle("Make me answer (no skip)", isOn: $checkins.requireAnswer)
                        ForEach(CheckInCatalog.all) { pack in
                            Toggle(isOn: Binding(
                                get: { checkins.optedPackIds.contains(pack.id) },
                                set: { on in
                                    if on { checkins.optedPackIds.insert(pack.id) }
                                    else { checkins.optedPackIds.remove(pack.id) }
                                })) {
                                Label(pack.title, systemImage: pack.symbol)
                            }
                        }
                        if !checkInResponses.isEmpty {
                            Text("You've skipped \(skipRate)% of check-ins.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Check-ins")
                } footer: {
                    Text("Optional, ignorable nudges to notice your body and attention (0004). Skipping is fine — it's just information.")
                }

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

                Section {
                    NavigationLink {
                        PacksView()
                    } label: { Label("Reason packs", systemImage: "rectangle.stack.badge.plus") }
                }

                Section {
                    NavigationLink {
                        MindfulBrowserView()
                    } label: { Label("Mindful browser", systemImage: "globe") }
                } footer: {
                    Text("Browse here to reflect before watched sites — the most private option, all on device (0002).")
                }

                Section {
                    Button {
                        showingShare = true
                    } label: { Label("Apps in Review", systemImage: "person.crop.square.badge.camera") }
                } header: {
                    Text("Share")
                } footer: {
                    Text("Your archetype + a card per app — a swipeable recap, generated on device, sensitive apps excluded.")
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
            .sheet(isPresented: $showingPaywall) { PaywallView() }
            .sheet(isPresented: $showingShare) { RecapCarouselView() }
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
