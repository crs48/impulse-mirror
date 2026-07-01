import SwiftUI
import SwiftData

/// Curate the **tracked apps** (0016/0024): the set the mirror charts and that each
/// gets its own generated per-app action.
///
/// Tapping a row tracks the app if needed and routes into its setup card
/// ([`AppSetupView`](../Help/SetupGuide.swift)) — tracking leads into setup, it isn't
/// just a checkmark. Untracking (swipe) is soft: the row and history are kept, the app
/// just drops from the mirror and its generated action goes away; re-tracking restores
/// it. Common apps come from [`SchemeRegistry`](../Core/SchemeRegistry.swift); anything
/// else is added via `AddTargetView`.
///
/// Reusable from Settings and onboarding — embed it; the host provides navigation.
struct TrackedAppsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    @State private var showingAdd = false
    @State private var setupTarget: Target?

    var body: some View {
        Form {
            Section {
                ForEach(rows) { row in
                    Button { open(row) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: row.symbol)
                                .frame(width: 28)
                                .foregroundStyle(row.isTracked ? Color.accentColor : Color.secondary)
                            Text(row.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            status(row)
                        }
                    }
                    .swipeActions {
                        if row.isTracked {
                            Button("Untrack", role: .destructive) { untrack(row) }
                        }
                    }
                }
            } header: {
                Text("Tap an app to set it up or test it")
            } footer: {
                Text("Each app gets its own quick Shortcuts automation — adding one walks you through it. Untracking keeps your history and just removes the app's action; turn it back on anytime.")
            }

            Section {
                Button { showingAdd = true } label: {
                    Label("Add a custom app", systemImage: "plus")
                }
            }
        }
        .navigationTitle("Apps you track")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .sheet(isPresented: $showingAdd) {
            AddTargetView(nextSortOrder: targets.count) { setupTarget = $0 }
        }
        .sheet(item: $setupTarget) { target in
            NavigationStack {
                AppSetupView(target: target) { setupTarget = nil }
                    .navigationTitle("Set up \(target.displayName)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { setupTarget = nil } }
                    }
            }
        }
    }

    /// Data-driven per-app status (0024): a "Test" chip until the automation fires,
    /// then "✓ working". Untracked apps show an add affordance.
    @ViewBuilder
    private func status(_ row: Row) -> some View {
        if !row.isTracked {
            Image(systemName: "plus.circle").foregroundStyle(.secondary)
        } else if let t = row.target, AutomationVerification.hasFired(targetId: t.id) {
            Label("Working", systemImage: "checkmark.seal.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption).foregroundStyle(.green)
        } else {
            Text("Test")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                .foregroundStyle(Color.accentColor)
        }
    }

    // MARK: Rows

    /// A unified, stable row: every known app plus any custom targets the user added.
    private struct Row: Identifiable {
        let id: String          // normalized scheme (stable across launches)
        let name: String
        let symbol: String
        let scheme: String
        let isTracked: Bool
        let target: Target?     // the backing target, if one exists yet
    }

    private var rows: [Row] {
        var byScheme: [String: Target] = [:]
        for t in targets where !t.urlScheme.isEmpty { byScheme[t.urlScheme] = t }

        var seen = Set<String>()
        var result: [Row] = []

        // 1) Known apps, in registry order — checked if a tracked target exists.
        for entry in SchemeRegistry.known {
            let scheme = SchemeRegistry.normalize(entry.scheme)
            seen.insert(scheme)
            let t = byScheme[scheme]
            result.append(Row(id: scheme, name: entry.name, symbol: entry.symbol,
                              scheme: scheme, isTracked: t?.isTracked ?? false, target: t))
        }
        // 2) Custom targets not represented by a known entry.
        for t in targets where !seen.contains(t.urlScheme) {
            result.append(Row(id: t.urlScheme.isEmpty ? t.id.uuidString : t.urlScheme,
                              name: t.displayName, symbol: t.sfSymbol,
                              scheme: t.urlScheme, isTracked: t.isTracked, target: t))
        }
        return result
    }

    /// Tap: track the app if needed, (re)generate its per-app action, then route into
    /// its setup card — tracking must lead into setup, not just flip a checkmark (0024).
    private func open(_ row: Row) {
        let target: Target
        if let t = row.target {
            if !t.isTracked { t.isTracked = true }
            target = t
        } else {
            // First time tracking a known app: create its target.
            target = Target(displayName: row.name,
                            urlScheme: row.scheme,
                            sfSymbol: row.symbol,
                            sortOrder: targets.count)
            ctx.insert(target)
        }
        try? ctx.save()
        AppShortcutsRefresher.refresh()   // generated actions now include this app
        setupTarget = target
    }

    /// Soft untrack — keeps the row + history, drops the app from the picker and its
    /// generated action.
    private func untrack(_ row: Row) {
        guard let t = row.target else { return }
        t.isTracked = false
        try? ctx.save()
        AppShortcutsRefresher.refresh()
    }
}
