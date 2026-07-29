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

        let all = try ctx.fetch(FetchDescriptor<Reach>())
        // The one counting boundary (0035). (The per-reach sensitive filter left
        // with the flag — 0054 went flat; the review sits behind the app lock.)
        let reaches = MirrorStats.reaches(all)
        // Both windows are half-open, ending at `now` (0054 review). Generation
        // runs at the first app-open AFTER the week closes, so an unbounded
        // current window would sweep in reaches that belong to the week already
        // underway — counting them twice across consecutive reviews, and
        // disagreeing with the corpus contribution, which is bounded here too.
        let thisWeek = reaches.filter { $0.at >= weekStart && $0.at < now }
        let prior = reaches.filter { $0.at >= priorStart && $0.at < weekStart }
        guard !thisWeek.isEmpty else { return nil }

        let apps = appWeeks(thisWeek: thisWeek, prior: prior, firstWeek: prior.isEmpty)
        return WeeklyDigest(version: 1,
                            weekEnding: dayString(now),
                            firstWeek: prior.isEmpty,
                            lastHeadline: nil,   // stored reviews arrive with 0038 Stage 3
                            apps: apps,
                            findings: [],        // 0037's InsightEngine, when it lands
                            hourHistogram: histogram(thisWeek),
                            reachLog: thisWeek.sorted { $0.at < $1.at }.map(logRow),
                            reflections: reflections(for: thisWeek))
    }

    // MARK: - Layers

    private static func appName(_ r: Reach) -> String {
        r.target?.displayName ?? r.webTarget?.displayName ?? "an app"
    }

    /// "Mon | 9:12pm | Instagram | bored" — day, time, app, the user's words (0054:
    /// no outcome column; whether a reach opened is not tracked).
    private static func logRow(_ r: Reach) -> String {
        let day = format(r.at, "EEE")
        let time = format(r.at, "h:mma").lowercased()
        // Freeform answers can run to essays; the log carries an excerpt and
        // the full text rides in the reflections layer.
        var words = r.reflection?.lowercased() ?? "no reason given"
        if words.count > 60 { words = String(words.prefix(57)) + "..." }
        words = words.replacingOccurrences(of: " | ", with: " / ")   // keep the row parsable
        return "\(day) | \(time) | \(appName(r)) | \(words)"
    }

    private static func appWeeks(thisWeek: [Reach], prior: [Reach],
                                 firstWeek: Bool) -> [WeeklyDigest.AppWeek] {
        let groups = Dictionary(grouping: thisWeek, by: appName)
        let priorCounts = Dictionary(grouping: prior, by: appName).mapValues(\.count)
        return groups.map { name, rows -> WeeklyDigest.AppWeek in
            let reachCount = rows.count
            var comparison: String?
            if !firstWeek {
                let before = priorCounts[name] ?? 0
                comparison = reachCount > before ? "\(reachCount) reaches, up from \(before) last week"
                           : reachCount < before ? "\(reachCount) reaches, down from \(before) last week"
                           : "\(reachCount) reaches, same as last week"
            }
            let hours = rows.map { Calendar.current.component(.hour, from: $0.at) }
            return WeeklyDigest.AppWeek(app: name, reaches: reachCount,
                                        comparison: comparison,
                                        peakHour: mode(hours))
        }
        .sorted { $0.reaches > $1.reaches }
    }

    private static func histogram(_ rows: [Reach]) -> [Int] {
        var buckets = Array(repeating: 0, count: 24)
        for r in rows { buckets[Calendar.current.component(.hour, from: r.at)] += 1 }
        return buckets
    }

    /// Builds one single-turn thread per reach that carries the user's own words.
    /// There is no dialogue (0045): each reach has at most one reflection, the text on
    /// `Reach.reflection`, so a "thread" is a lone user turn. `reaches` are already
    /// counted and non-sensitive (see `build`), so every thread is a counted reach.
    @MainActor
    private static func reflections(for reaches: [Reach]) -> [String]? {
        let threads = reaches.compactMap { reach -> ReflectionSelector.Thread? in
            guard let text = reach.reflection?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return ReflectionSelector.Thread(
                appName: appName(reach),
                startedAt: reach.at,
                isCountedReach: true,
                turns: [(isUser: true, text: text, isProbe: false)])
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
