import SwiftUI
import SwiftData

/// Home screen: the list of tracked apps. Tap one to open its mirror; add or manage
/// apps via the + (the "Apps you track" screen). Untracked apps are hidden here but
/// their data is kept in the store (0016).
struct TargetsListView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    // Only tracked apps show here; untracking hides the row but keeps the Target +
    // its history (manage in Settings → Apps you track) (0016).
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var targets: [Target]

    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var exportItem: ExportItem?

    // 0035 — mirrored from InterceptionPause (UserDefaults isn't observable);
    // refreshed on appear / re-activation / any control that changes it, so an
    // expired pause drops the banner without a relaunch.
    @State private var pausedUntil: Date?

    var body: some View {
        NavigationStack {
            Group {
                if targets.isEmpty {
                    // No list to blend into here, so the banner just stacks above
                    // the empty state on the plain background.
                    VStack(spacing: 0) {
                        if let until = pausedUntil {
                            pausedBanner(until: until)
                                .padding(.horizontal)
                                .padding(.top, 8)
                        }
                        emptyState
                    }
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
                ToolbarItemGroup(placement: .compatTopBarTrailing) {
                    // 0035 — pre-pause without triggering an interception first
                    // ("meeting in five minutes"). Same presets as the chat's zzz.
                    Menu {
                        Section("Pause Attention Mirror for") {
                            ForEach(PausePreset.menuCases, id: \.self) { preset in
                                Button(preset.label) {
                                    InterceptionPause.pause(until: preset.endDate())
                                    refreshPause()
                                }
                            }
                        }
                    } label: { Image(systemName: "zzz") }
                    .accessibilityLabel("Pause reflections")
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
            .onAppear { refreshPause() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshPause() }
            }
            // Settings hosts its own pause row (0035) — re-read when it closes.
            .onChange(of: showingSettings) { _, showing in
                if !showing { refreshPause() }
            }
        }
    }

    private func refreshPause() { pausedUntil = InterceptionPause.until() }

    private func pausedBanner(until: Date) -> some View {
        PausedBanner(until: until) {
            InterceptionPause.resume()
            refreshPause()
        }
    }

    private var list: some View {
        List {
            // The paused card rides inside the list as a chromeless section (the
            // AskAppView tip-card pattern), so it shares the grouped background,
            // aligns with the cards, and scrolls with them.
            if let until = pausedUntil {
                Section {
                    pausedBanner(until: until)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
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
