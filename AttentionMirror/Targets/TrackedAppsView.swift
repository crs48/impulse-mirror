import SwiftUI
import SwiftData

/// Curate the **tracked apps** (0016/0031): the set the mirror charts and that each
/// gets its own generated per-app action.
///
/// Tapping a row tracks the app if needed and routes into its setup card
/// ([`AppSetupView`](../Help/AppSetupView.swift)) — tracking leads into setup, it isn't
/// just a checkmark. Untracking (swipe) is soft: the row and history are kept, the app
/// just drops from the mirror and its generated action goes away; re-tracking restores
/// it. The apps on offer are [`SchemeRegistry.known`](../Core/SchemeRegistry.swift) and
/// nothing else (0059) — plus whatever custom targets a pre-0059 build already created,
/// which are grandfathered (see `rows`).
///
/// Reusable from Settings and onboarding — embed it; the host provides navigation.
struct TrackedAppsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Target.sortOrder) private var targets: [Target]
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

            // 0059 — the "Add a custom app" form lived here. Tracking is the shipped
            // catalog only now, which means an app we do not ship cannot be tracked and
            // we get no signal about which one the user wanted. That is deliberate for
            // this release: a request row (GitHub issue, mailto, site form) was weighed
            // and declined, since each buys a thin signal for a permanent surface and,
            // in two cases, an amendment to the published Contact copy. A more
            // comprehensive answer comes later.
        }
        .utilityGround()   // 0060 phase 4: the ground only; Form/List structure stays
        .navigationTitle("Apps you track")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .sheet(item: $setupTarget) { target in
            NavigationStack {
                AppSetupView(target: target,
                             onDone: { setupTarget = nil },
                             onUntrack: {
                                 target.isTracked = false
                                 Target.pruneResidue(for: target.id)
                                 ctx.saveRecordingFailure()
                                 setupTarget = nil
                             })
                    .navigationTitle("Set up \(target.displayName)")
                    .inlineNavigationTitle()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { setupTarget = nil } }
                    }
            }
        }
    }

    /// Data-driven per-app status (0031): a "Test" chip until the automation fires,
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

    /// A unified, stable row: every known app plus any custom targets a pre-0059 build
    /// created. That second group is the **grandfathering clause** (0059), not an
    /// oversight: the form that made them is gone, but the apps themselves are the
    /// user's, with the user's reflections attached, so they keep their row, their
    /// history, and their automation.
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
        // 2) Grandfathered custom targets not represented by a known entry (0059).
        for t in targets where !seen.contains(t.urlScheme) {
            result.append(Row(id: t.urlScheme.isEmpty ? t.id.uuidString : t.urlScheme,
                              name: t.displayName, symbol: t.sfSymbol,
                              scheme: t.urlScheme, isTracked: t.isTracked, target: t))
        }
        return result
    }

    /// Tap: track the app if needed, then route into its setup card — tracking must
    /// lead into setup, not just flip a checkmark (0031).
    private func open(_ row: Row) {
        // 0059 — the onboarding funnel's key step. This lived in the deleted custom-app
        // form, which meant it only ever fired for the rare user whose *first* app was
        // a custom one. Read before the insert, and sent only once the save succeeds:
        // a conversion we report but did not persist is worse than one we miss. The
        // event carries no app name — see AnalyticsEvent.
        let isFirst = targets.isEmpty
        let target: Target
        if let t = row.target {
            if !t.isTracked { t.isTracked = true }
            target = t
        } else {
            // First time tracking a known app: create its target.
            target = Target(displayName: row.name,
                            urlScheme: row.scheme,
                            sfSymbol: row.symbol,
                            catalogKey: SchemeRegistry.key(forScheme: row.scheme),
                            sortOrder: targets.count)
            ctx.insert(target)
        }
        ctx.saveRecordingFailure()
        if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
        setupTarget = target
    }

    /// Soft untrack — keeps the row + history, drops the app from the picker (and from
    /// the action's App-field suggestions).
    private func untrack(_ row: Row) {
        guard let t = row.target else { return }
        t.isTracked = false
        Target.pruneResidue(for: t.id)
        ctx.saveRecordingFailure()
    }
}
