#if DEBUG
import Foundation
import SwiftData

/// The lab's "my real week" source (0041): builds a digest from the developer's
/// own SwiftData — real counts via the MirrorStats counting boundary, the real
/// reach log, and real reflection transcripts through ReflectionSelector.
/// `findings` stays empty until 0037's InsightEngine lands. DEBUG-only: this
/// feeds the BYOK lab call the developer triggers themselves; the ship-time
/// consent gates (0038 Stage 4) stand between this and any release build.
enum RealWeekDigest {
    @MainActor
    static func build(ctx: ModelContext, now: Date = Date()) -> WeeklyDigest? {
        let cal = Calendar.current
        let weekStart = cal.date(byAdding: .day, value: -7, to: now)!
        let priorStart = cal.date(byAdding: .day, value: -14, to: now)!

        let allAttempts = (try? ctx.fetch(FetchDescriptor<Attempt>())) ?? []
        // The one counting boundary (0035), then the 0041 privacy floor:
        // sensitive targets are excluded from every layer, aggregates included.
        let reaches = MirrorStats.reaches(allAttempts)
            .filter { !($0.target?.isSensitive ?? false) && !($0.webTarget?.isSensitive ?? false) }
        // 0044: an open is its own row linked back to the reach, so "did this reach
        // become an open" is a lookup, not a field on the row. Compute it once.
        let openedIds = openedReachIds(allAttempts)
        let thisWeek = reaches.filter { $0.startedAt >= weekStart }
        let prior = reaches.filter { $0.startedAt >= priorStart && $0.startedAt < weekStart }
        guard !thisWeek.isEmpty else { return nil }

        let apps = appWeeks(thisWeek: thisWeek, prior: prior,
                            firstWeek: prior.isEmpty, openedIds: openedIds)
        return WeeklyDigest(version: 1,
                            weekEnding: dayString(now),
                            firstWeek: prior.isEmpty,
                            lastHeadline: nil,   // stored reviews arrive with 0038 Stage 3
                            apps: apps,
                            findings: [],        // 0037's InsightEngine, when it lands
                            hourHistogram: histogram(thisWeek),
                            reachLog: thisWeek.sorted { $0.startedAt < $1.startedAt }
                                              .map { logRow($0, openedIds: openedIds) },
                            reflections: reflections(for: thisWeek))
    }

    /// Reach ids that turned into opens (0044): a `paused` reach is its own open, and
    /// an `interception` is opened when a later `cooldown`/`paused` open resolves it.
    @MainActor
    private static func openedReachIds(_ all: [Attempt]) -> Set<UUID> {
        var ids = Set(all.filter { $0.outcome == Outcome.paused }.map(\.id))
        ids.formUnion(MirrorStats.opens(all).compactMap(\.resolvesId))
        return ids
    }

    // MARK: - Layers

    private static func appName(_ a: Attempt) -> String {
        a.target?.displayName ?? a.webTarget?.displayName ?? "an app"
    }

    /// "Mon | 9:12pm | Instagram | bored | opened"
    private static func logRow(_ a: Attempt, openedIds: Set<UUID>) -> String {
        let day = format(a.startedAt, "EEE")
        let time = format(a.startedAt, "h:mma").lowercased()
        // Freeform answers can run to essays; the log carries an excerpt and
        // the full text rides in the reflections layer.
        var reason = a.reasonLabel?.lowercased() ?? a.canonicalKey ?? "no reason given"
        if reason.count > 60 { reason = String(reason.prefix(57)) + "..." }
        reason = reason.replacingOccurrences(of: " | ", with: " / ")   // keep the row parsable
        let outcome = openedIds.contains(a.id) ? "opened" : "walked away"
        return "\(day) | \(time) | \(appName(a)) | \(reason) | \(outcome)"
    }

    private static func appWeeks(thisWeek: [Attempt], prior: [Attempt],
                                 firstWeek: Bool, openedIds: Set<UUID>) -> [WeeklyDigest.AppWeek] {
        let groups = Dictionary(grouping: thisWeek, by: appName)
        let priorCounts = Dictionary(grouping: prior, by: appName).mapValues(\.count)
        return groups.map { name, rows -> WeeklyDigest.AppWeek in
            let reachCount = rows.count
            let opens = rows.filter { openedIds.contains($0.id) }.count
            var comparison: String?
            if !firstWeek {
                let before = priorCounts[name] ?? 0
                comparison = reachCount > before ? "\(reachCount) reaches, up from \(before) last week"
                           : reachCount < before ? "\(reachCount) reaches, down from \(before) last week"
                           : "\(reachCount) reaches, same as last week"
            }
            let reasons = rows.compactMap(\.canonicalKey)
            let hours = rows.map { Calendar.current.component(.hour, from: $0.startedAt) }
            return WeeklyDigest.AppWeek(app: name, reaches: reachCount, opens: opens,
                                        comparison: comparison,
                                        topReason: mode(reasons),
                                        peakHour: mode(hours))
        }
        .sorted { $0.reaches > $1.reaches }
    }

    private static func histogram(_ rows: [Attempt]) -> [Int] {
        var buckets = Array(repeating: 0, count: 24)
        for r in rows { buckets[Calendar.current.component(.hour, from: r.startedAt)] += 1 }
        return buckets
    }

    /// Builds one single-turn thread per reach that carries the user's own words.
    /// Post-0044 there is no dialogue: each reach has at most one reflection, the text
    /// on `Attempt.reasonLabel` (mirrored into a JournalEntry), so a "thread" is a lone
    /// user turn. `reaches` are already counted and non-sensitive (see `build`), so
    /// every thread is a counted reach.
    @MainActor
    private static func reflections(for reaches: [Attempt]) -> [String]? {
        let threads = reaches.compactMap { attempt -> ReflectionSelector.Thread? in
            guard let text = attempt.reasonLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            let sensitive = (attempt.target?.isSensitive ?? false)
                         || (attempt.webTarget?.isSensitive ?? false)
            return ReflectionSelector.Thread(
                appName: appName(attempt),
                startedAt: attempt.startedAt,
                isCountedReach: true,
                turns: [(isUser: true, text: text, isSensitive: sensitive, isProbe: false)])
        }
        let selected = ReflectionSelector.select(threads)
        return selected.isEmpty ? nil : selected.map { ReflectionSelector.renderBlock($0) }
    }

    // MARK: - Small helpers

    private static func mode<T: Hashable>(_ values: [T]) -> T? {
        Dictionary(grouping: values, by: { $0 }).max { $0.value.count < $1.value.count }?.key
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let df = DateFormatter()
        df.dateFormat = pattern
        return df.string(from: date)
    }

    private static func dayString(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}
#endif
