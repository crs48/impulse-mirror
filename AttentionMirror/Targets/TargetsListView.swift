import SwiftUI
import SwiftData

/// Home screen: the list of target apps. Add / delete / reorder, navigate to a
/// target's mirror, and (for development + as a real "reflect now") trigger the
/// reflection preview route.
struct TargetsListView: View {
    @Environment(\.modelContext) private var ctx
    // Only tracked apps show here; untracking hides the row but keeps the Target +
    // its history (manage in Settings → Apps you track) (0016).
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var targets: [Target]

    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var showingPaywall = false
    @State private var exportItem: ExportItem?
    @State private var ent = Entitlements.shared

    var body: some View {
        NavigationStack {
            Group {
                if targets.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("Attention Mirror")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { addApp() } label: { Label("Add app", systemImage: "plus") }
                        Button {
                            OnboardingState.shared.restart()
                        } label: { Label("Replay intro", systemImage: "sparkles") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add app or replay intro")
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        if let url = AttemptsExport.write(ctx: ctx) { exportItem = ExportItem(url: url) }
                    } label: {
                        Label("Export data", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                // Same screen as Settings → "Apps you track": toggle known apps or
                // add a custom one, so adding and managing are one consistent surface.
                NavigationStack { TrackedAppsView() }
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showingPaywall) { PaywallView() }
            .sheet(item: $exportItem) { item in
                ShareLink(item: item.url) {
                    Label("Share attention-mirror-export.json", systemImage: "doc.text")
                }
                .padding()
                .presentationDetents([.medium])
            }
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(targets) { target in
                    NavigationLink {
                        MirrorView(target: target)
                    } label: {
                        TargetRow(target: target)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No apps yet", systemImage: "square.grid.2x2")
        } description: {
            Text("Add the apps you want to pause and reflect on before opening.")
        } actions: {
            Button("Add an app") { addApp() }
                .buttonStyle(.borderedProminent)
        }
    }

    /// Free tier covers a couple of apps; beyond that, Pro (0006).
    private func addApp() {
        if !ent.isPro && targets.count >= ent.freeAppLimit {
            showingPaywall = true
        } else {
            showingAdd = true
        }
    }

}

private struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct TargetRow: View {
    let target: Target

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: target.sfSymbol)
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(.primary)
            Text(target.displayName)
                .font(.system(.body, design: .rounded).weight(.medium))
            Spacer()
        }
    }
}
