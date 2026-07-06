import SwiftUI
import SwiftData

/// Home screen: the list of tracked apps. Tap one to open its mirror; add or manage
/// apps via the + (the "Apps you track" screen). Untracked apps are hidden here but
/// their data is kept in the store (0016).
struct TargetsListView: View {
    @Environment(\.modelContext) private var ctx
    // Only tracked apps show here; untracking hides the row but keeps the Target +
    // its history (manage in Settings → Apps you track) (0016).
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var targets: [Target]

    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var exportItem: ExportItem?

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
                ToolbarItem(placement: .compatTopBarLeading) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .compatTopBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add app")
                }
                ToolbarItem(placement: .compatBottomBar) {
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
                // macOS (0034): the catalog of URL schemes is meaningless there —
                // pick from what's actually installed, keyed by bundle id.
                #if os(macOS)
                NavigationStack { MacAppPicker() }
                    .frame(minWidth: 440, minHeight: 480)
                #else
                NavigationStack { TrackedAppsView() }
                #endif
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(item: $exportItem) { item in
                ShareLink(item: item.url) {
                    Label("Share attention-mirror-export.json", systemImage: "doc.text")
                }
                .padding()
                .compatDetents([.medium])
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
            Button("Add an app") { showingAdd = true }
                .buttonStyle(.borderedProminent)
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
