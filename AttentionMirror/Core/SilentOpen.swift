import Foundation
import SwiftData

/// Logs the silent branches of the gate as `Attempt` rows (0038). Every automation
/// fire is a real event; this records the ones that slid through (the app opened):
///
/// - **`paused`** — the app opened while globally paused, no interception. A reach
///   and an open in one row.
/// - **`cooldown`** — the app opened inside the re-trigger window a prior interception
///   left, so it's the *resolution* of that reach. Recorded **only if** we can link it
///   to that interception; a silent-in-window fire with none behind it is not
///   recorded. There is no separate `opened` row to double against, so nothing needs
///   suppressing beyond that — an unlinkable cooldown just isn't an open we made.
enum SilentOpen {
    @MainActor
    static func log(_ outcome: String, targetId: UUID?, surface: String) {
        // A deliberate self-open we triggered (e.g. "Test return") fires the
        // automation but isn't a reach/open — swallow the one fire it provokes so it
        // can't mis-link to an unrelated recent interception on the all-apps path.
        if SelfOpen.consumeIfActive() { return }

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
    /// Scoped query (not a blanket top-N) so a burst of opens can't push it out.
    @MainActor
    private static func recentInterception(targetId: UUID?, ctx: ModelContext) -> Attempt? {
        let cutoff = Date().addingTimeInterval(-RetriggerGuard.window)
        let interception = Outcome.interception
        var d: FetchDescriptor<Attempt>
        if let tid = targetId {
            d = FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.outcome == interception && $0.startedAt >= cutoff && $0.target?.id == tid },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        } else {
            d = FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.outcome == interception && $0.startedAt >= cutoff },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        }
        d.fetchLimit = 1
        return (try? ctx.fetch(d))?.first
    }
}

/// One-shot, cross-process guard for an app-launch **we** trigger (currently only
/// "Test return" while adding a custom app). The launch fires the automation, but it
/// isn't a reach — mark it, and `SilentOpen` swallows the single fire it provokes.
enum SelfOpen {
    private static let stamps = StampWindow(namespace: "selfOpen", window: RetriggerGuard.window)

    static func mark() { stamps.stampAny() }

    /// True (and disarmed) if a self-open is pending — one-shot, so a genuine open
    /// moments later isn't also swallowed.
    static func consumeIfActive() -> Bool {
        guard stamps.isWithin(nil) else { return false }
        stamps.clearAny()
        return true
    }
}
