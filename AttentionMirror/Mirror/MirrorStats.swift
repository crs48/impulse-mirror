import Foundation
import SwiftData

/// Lightweight read helpers over `Attempt` for the reflection top line and the
/// mirror dashboard (0005). Aggregates on reason label in v0; will aggregate on
/// `canonicalKey` once 0003 lands.
enum MirrorStats {

    /// One glanceable line for the reflection screen's content layer. Pure over a
    /// fetched set and `nonisolated`, so callers can run it off the main actor
    /// (see `ReflectionView.loadStats`). Single source of truth for this copy.
    nonisolated static func glanceLine(opens: [Attempt], appName: String) -> String {
        guard !opens.isEmpty else { return "First time reflecting on \(appName)." }
        let counts = Dictionary(grouping: opens, by: { $0.reasonLabel ?? "—" })
        if let top = counts.max(by: { $0.value.count < $1.value.count }), top.key != "—" {
            return "You usually open \(appName) when: \(top.key)."
        }
        return "\(opens.count) reflections so far on \(appName)."
    }

    /// Daily open counts over the last `days`, oldest→newest. Pure/nonisolated so it
    /// can run off-main; the per-target/per-reason fetch is the caller's job.
    nonisolated static func series(_ items: [Attempt], days: Int) -> [Int] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let byDay = Dictionary(grouping: items, by: { cal.startOfDay(for: $0.startedAt) })
        return (0..<days).reversed().compactMap { off in
            guard let day = cal.date(byAdding: .day, value: -off, to: today) else { return nil }
            return (byDay[day] ?? []).count
        }
    }

    struct ReasonCount: Identifiable {
        var id: String { label }
        let label: String
        let opens: Int
    }

    struct DayCount: Identifiable {
        var id: Date { day }
        let day: Date
        let opens: Int
        let dismisses: Int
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

    /// Daily opened/dismissed counts for the last `days` days — powers the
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
            return DayCount(day: day,
                            opens: items.filter { $0.outcome == Outcome.opened }.count,
                            dismisses: items.filter { $0.outcome == Outcome.dismissed }.count)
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
            return DayCount(day: day, opens: (byDay[day] ?? []).count, dismisses: 0)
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

    @MainActor
    static func openVsDismiss(for target: Target, in ctx: ModelContext) -> (opened: Int, dismissed: Int) {
        let all = allAttempts(for: target, in: ctx)
        return (all.filter { $0.outcome == Outcome.opened }.count,
                all.filter { $0.outcome == Outcome.dismissed }.count)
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
