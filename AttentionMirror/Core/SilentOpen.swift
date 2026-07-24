import Foundation
import SwiftData

/// Logs the silent branches of the gate as `Attempt` rows (0038). Every automation
/// fire is a real event; this records the ones that slid through (the app opened):
///
/// - **`paused`** — the app opened while globally paused, no interception. A reach
///   and an open in one row.
/// - **`cooldown`** — the app opened inside the re-trigger window a prior interception
///   left, so it's the *resolution* of that reach. Recorded **only if** we can link it
///   to that interception; a silent-in-window fire with none behind it (a self-open
///   like "test this scheme") is simply not recorded. This replaces the old
///   `DeepLinkEcho` suppression: there is no separate `opened` row to double against,
///   so nothing needs suppressing — an unlinkable cooldown just isn't an open we made.
enum SilentOpen {
    @MainActor
    static func log(_ outcome: String, targetId: UUID?, surface: String) {
        let ctx = AppDatabase.shared.context
        var resolvesId: UUID?
        if outcome == Outcome.cooldown {
            guard let reach = recentInterception(targetId: targetId, ctx: ctx) else { return }
            resolvesId = reach.id
        }
        ctx.insert(Attempt(target: targetId.flatMap { TargetStore.shared.target(id: $0) },
                           reasonLabel: nil, canonicalKey: nil,
                           outcome: outcome, resolvesId: resolvesId,
                           startedAt: Date(), surface: surface))
        try? ctx.save()
    }

    /// The most recent `interception` for this target within the re-trigger window —
    /// the reach this open resolves. nil target → the all-apps case (match any).
    @MainActor
    private static func recentInterception(targetId: UUID?, ctx: ModelContext) -> Attempt? {
        let cutoff = Date().addingTimeInterval(-RetriggerGuard.window)
        var d = FetchDescriptor<Attempt>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = 12
        let recent = (try? ctx.fetch(d)) ?? []
        return recent.first { a in
            a.outcome == Outcome.interception
                && a.startedAt >= cutoff
                && (targetId == nil || a.target?.id == targetId)
        }
    }
}
