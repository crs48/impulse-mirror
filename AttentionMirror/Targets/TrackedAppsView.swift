import SwiftUI
import SwiftData

/// Curate the **tracked apps** (0016): the set that the in-moment picker
/// ([`WhichAppView`](../Reflection/WhichAppView.swift)) offers and the mirror charts.
///
/// Tapping a row toggles tracking. Turning an app **off is soft** — its row and all
/// its history are kept, it just stops being offered; turning it back on restores it
/// instantly. Common apps come from [`SchemeRegistry`](../Core/SchemeRegistry.swift)
/// (one tap to start tracking); anything else is added via `AddTargetView`.
///
/// Reusable from Settings and onboarding — embed it; the host provides navigation.
struct TrackedAppsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    @State private var showingAdd = false

    var body: some View {
        Form {
            Section {
                ForEach(rows) { row in
                    Button { toggle(row) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: row.symbol)
                                .frame(width: 28)
                                .foregroundStyle(row.isTracked ? Color.accentColor : Color.secondary)
                            Text(row.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: row.isTracked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(row.isTracked ? Color.accentColor : Color.secondary.opacity(0.4))
                        }
                    }
                    .accessibilityAddTraits(row.isTracked ? [.isSelected] : [])
                }
            } header: {
                Text("Tap to track or untrack")
            } footer: {
                Text("Untracking keeps your history — the app just stops appearing in the picker, and you can turn it back on anytime. Add these same apps to your one Shortcuts automation so they trigger a reflection.")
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
            AddTargetView(nextSortOrder: targets.count)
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

    private func toggle(_ row: Row) {
        if let t = row.target {
            t.isTracked.toggle()                 // soft — keeps history either way
        } else {
            // First time tracking a known app: create its target.
            let target = Target(displayName: row.name,
                                urlScheme: row.scheme,
                                sfSymbol: row.symbol,
                                sortOrder: targets.count)
            ctx.insert(target)
        }
        try? ctx.save()
    }
}
