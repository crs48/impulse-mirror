import Foundation
import SwiftData

/// Builds a digest from this device's SwiftData (0041): real counts via the
/// MirrorStats counting boundary, the real reach log, and real reflection
/// transcripts through ReflectionSelector. `findings` stays empty until
/// 0037's InsightEngine lands. Promoted out of DEBUG for 0045: the weekly
/// close-out feeds it to the on-device TemplateWriter, which never leaves the
/// phone; the ship-time consent gates (0038 Stage 4) still stand between this
/// and any release-build *network* writer.
enum RealWeekDigest {
    /// Build the week, or return `nil` for a week that genuinely has no reaches.
    ///
    /// **Throws** when the store itself fails (0051). The pre-0051 code wrote
    /// `(try? ctx.fetch(…)) ?? []`, which made a thrown fetch indistinguishable
    /// from an empty week — one is the correct answer, the other is data loss, and
    /// the caller latched the week for both. Now `nil` means "correctly nothing"
    /// and a throw means "ask again later".
    @MainActor
    static func build(ctx: ModelContext, now: Date = Date()) throws -> WeeklyDigest? {
        let cal = Calendar.current
        let weekStart = cal.date(byAdding: .day, value: -7, to: now)!
        let priorStart = cal.date(byAdding: .day, value: -14, to: now)!

        let allAttempts = try ctx.fetch(FetchDescriptor<Attempt>())
        // The one counting boundary (0035), then the 0041 privacy floor:
        // sensitive targets are excluded from every layer, aggregates included.
        let reaches = MirrorStats.reaches(allAttempts)
            .filter { !($0.target?.isSensitive ?? false) && !($0.webTarget?.isSensitive ?? false) }
        let thisWeek = reaches.filter { $0.startedAt >= weekStart }
        let prior = reaches.filter { $0.startedAt >= priorStart && $0.startedAt < weekStart }
        guard !thisWeek.isEmpty else { return nil }

        let apps = appWeeks(thisWeek: thisWeek, prior: prior, firstWeek: prior.isEmpty)
        return WeeklyDigest(version: 1,
                            weekEnding: dayString(now),
                            firstWeek: prior.isEmpty,
                            lastHeadline: nil,   // stored reviews arrive with 0038 Stage 3
                            apps: apps,
                            findings: [],        // 0037's InsightEngine, when it lands
                            hourHistogram: histogram(thisWeek),
                            reachLog: thisWeek.sorted { $0.startedAt < $1.startedAt }
                                              .map(logRow),
                            reflections: reflections(for: thisWeek, ctx: ctx))
    }

    // MARK: - Layers

    private static func appName(_ a: Attempt) -> String {
        a.target?.displayName ?? a.webTarget?.displayName ?? "an app"
    }

    /// "Mon | 9:12pm | Instagram | bored | opened, after 45s of deciding"
    private static func logRow(_ a: Attempt) -> String {
        let day = format(a.startedAt, "EEE")
        let time = format(a.startedAt, "h:mma").lowercased()
        // Freeform answers can run to essays; the log carries an excerpt and
        // the full text rides in the reflections layer.
        var reason = a.reasonLabel?.lowercased() ?? a.canonicalKey ?? "no reason given"
        if reason.count > 60 { reason = String(reason.prefix(57)) + "..." }
        reason = reason.replacingOccurrences(of: " | ", with: " / ")   // keep the row parsable
        var outcome = Outcome.allOpens.contains(a.outcome) ? "opened" : "walked away"
        if a.secondsToDecide >= 30 {
            outcome += ", after \(Int(a.secondsToDecide))s of deciding"
        }
        if let feeling = a.feeling { outcome += ", felt \(feeling)" }
        return "\(day) | \(time) | \(appName(a)) | \(reason) | \(outcome)"
    }

    private static func appWeeks(thisWeek: [Attempt], prior: [Attempt],
                                 firstWeek: Bool) -> [WeeklyDigest.AppWeek] {
        let groups = Dictionary(grouping: thisWeek, by: appName)
        let priorCounts = Dictionary(grouping: prior, by: appName).mapValues(\.count)
        return groups.map { name, rows -> WeeklyDigest.AppWeek in
            let reachCount = rows.count
            let opens = rows.filter { Outcome.allOpens.contains($0.outcome) }.count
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

    /// Joins each attempt's ChatMessage thread and runs the selection policy.
    @MainActor
    private static func reflections(for reaches: [Attempt], ctx: ModelContext) -> [String]? {
        let ids = Set(reaches.map(\.id))
        let messages = (try? ctx.fetch(FetchDescriptor<ChatMessage>(
            sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let byAttempt = Dictionary(grouping: messages.filter {
            $0.attemptId.map(ids.contains) ?? false
        }, by: { $0.attemptId! })

        let threads = reaches.compactMap { attempt -> ReflectionSelector.Thread? in
            guard let turns = byAttempt[attempt.id], !turns.isEmpty else { return nil }
            return ReflectionSelector.Thread(
                appName: appName(attempt),
                startedAt: attempt.startedAt,
                isCountedReach: attempt.isCountedReach,
                turns: turns.compactMap { m in
                    // Stats cards and action chips are UI chrome, not dialogue.
                    guard m.kind != ChatKind.statsCard, m.kind != ChatKind.action else { return nil }
                    if m.kind == ChatKind.voice, m.transcriptStatus != "done" { return nil }
                    guard !m.text.isEmpty else { return nil }
                    return (isUser: m.role == ChatRole.user, text: m.text,
                            isSensitive: m.isSensitive, isProbe: m.kind == ChatKind.probe)
                })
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
