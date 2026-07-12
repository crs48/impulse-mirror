import Foundation
import SwiftData

/// Lightweight read helpers over `Attempt` for the reflection top line and the
/// mirror dashboard (0005). Aggregates on reason label in v0; will aggregate on
/// `canonicalKey` once 0003 lands.
enum MirrorStats {

    struct ReasonCount: Identifiable {
        var id: String { label }
        let label: String
        let opens: Int
    }

    struct DayCount: Identifiable {
        var id: Date { day }
        let day: Date
        let opens: Int          // confirmed opens
        let unconfirmed: Int    // attempts where an open wasn't confirmed
    }

    /// Per-canonical-reason "opened" counts (0003): rolls custom phrasings up into
    /// the fixed taxonomy so the mirror stays coherent.
    @MainActor
    static func byCanonical(for target: Target, in ctx: ModelContext) -> [ReasonCount] {
        let opens = attempts(for: target, outcome: Outcome.opened, in: ctx)
        return Dictionary(grouping: opens, by: { CanonicalReason.named($0.canonicalKey ?? "other").label })
            .map { ReasonCount(label: $0.key, opens: $0.value.count) }
            .sorted { $0.opens > $1.opens }
    }

    /// Daily opened/unconfirmed counts for the last `days` days — powers the
    /// git-open-log heatmap and sparklines (0005).
    @MainActor
    static func dailySeries(for target: Target, days: Int = 84, in ctx: ModelContext) -> [DayCount] {
        let cal = Calendar.current
        let all = allAttempts(for: target, in: ctx)
        let byDay = Dictionary(grouping: all, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = byDay[day] ?? []
            // 0035 — silent pass-throughs (paused / cooldown-window) are confirmed
            // opens: nothing interposed, the app simply opened. Day counts include
            // them; the reason breakdowns above stay "opened"-only (silent opens
            // carry no reason and would just inflate a "—" bucket).
            return DayCount(day: day,
                            opens: items.filter { [Outcome.opened, Outcome.paused, Outcome.cooldown].contains($0.outcome) }.count,
                            unconfirmed: items.filter { $0.outcome == Outcome.attempted }.count)
        }
    }

    /// Daily open counts for one reason label — a single sparkline series.
    @MainActor
    static func dailyOpens(for target: Target, reasonLabel: String, days: Int = 28, in ctx: ModelContext) -> [DayCount] {
        let cal = Calendar.current
        let opens = attempts(for: target, outcome: Outcome.opened, in: ctx)
            .filter { $0.reasonLabel == reasonLabel }
        let byDay = Dictionary(grouping: opens, by: { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayCount(day: day, opens: (byDay[day] ?? []).count, unconfirmed: 0)
        }
    }

    /// Per-reason "opened" counts for a target, descending.
    @MainActor
    static func byReason(for target: Target, in ctx: ModelContext) -> [ReasonCount] {
        let opens = attempts(for: target, outcome: Outcome.opened, in: ctx)
        return Dictionary(grouping: opens, by: { $0.reasonLabel ?? "—" })
            .map { ReasonCount(label: $0.key, opens: $0.value.count) }
            .sorted { $0.opens > $1.opens }
    }

    // MARK: - Fetch

    @MainActor
    private static func allAttempts(for target: Target, in ctx: ModelContext) -> [Attempt] {
        let id = target.id
        let descriptor = FetchDescriptor<Attempt>(
            predicate: #Predicate { $0.target?.id == id }
        )
        return (try? ctx.fetch(descriptor)) ?? []
    }

    @MainActor
    private static func attempts(for target: Target, outcome: String, in ctx: ModelContext) -> [Attempt] {
        allAttempts(for: target, in: ctx).filter { $0.outcome == outcome }
    }
}
