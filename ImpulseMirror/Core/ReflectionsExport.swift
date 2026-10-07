import Foundation
import SwiftData

/// Exports the user's reach log as JSON for the share sheet — local-first: your
/// data is yours (0009, reworked 0045, slimmed 0054). A plain user feature since
/// 0086: the button lives in Settings' Privacy section, always visible (it spent
/// 0066–0086 as a developer row).
///
/// **Reach-centric since schema 7 (0093).** It was reflection-centric until
/// then — one row per reach that carried words — which quietly dropped the
/// majority of the log: every skipped intercept, every reach that slid through
/// while paused, every close question tapped and abandoned. Those rows are the
/// denominator. Without them the file cannot reproduce the count the mirror
/// itself shows, so it could not be analysed, only read. Now every stored reach
/// exports, and a row with no words says so in `inputMethod`.
///
/// Nothing in the file is redacted. Sensitivity went flat in 0054 (there is no
/// per-target flag to honour), and the export carries every reflection in full;
/// the flat app lock covers the button instead. The only rows withheld are the
/// two DEBUG fabrications, which are not the user's data at all.
///
/// ## Deferred: stream the write (0093)
///
/// `write` does everything at once and on the main actor. It materialises every
/// `Reach` the store holds, then a parallel array of rows, then the whole
/// pretty-printed `Data`, and only then writes a byte — so peak memory scales
/// with the length of the user's history, and the UI is frozen throughout.
/// Measured on the simulator, at 100 reaches a day: a month is 1.0MB / 0.08s,
/// three months 3.1MB / 0.23s, a year 36,500 rows for 12.6MB / 1.03s. Strictly
/// linear, ~362 bytes and ~28µs a row, so a phone at a year means seconds of
/// held main thread, and three years extrapolates to ~38MB. That extrapolation
/// is NOT measured: the 109,500-row probe died while seeding its own in-memory
/// store, which says nothing about this code.
///
/// Deliberately not fixed yet, because a year works and the measurement says
/// the shape is linear rather than cliff-edged. The fix, when a multi-year
/// store is worth the code: page the fetch with `fetchOffset` / `fetchLimit`
/// and append each encoded row to a `FileHandle`, which holds memory flat at
/// any history length, and run it against a background `ModelActor` context so
/// the main thread stays free. Pretty-printing stays either way (Ananta) — it
/// is ~35% of the bytes and the file is meant to be readable.
///
/// Whoever does it: `ExportReflectionsRow` latches on `isWriting` today, and
/// that latch is only double-tap protection, not a cure for the freeze.
enum ReflectionsExport {
    /// `inputMethod` for a reach that holds no words: a skipped intercept, a
    /// paused slide-through, an abandoned close question. Not an `InputMethod`
    /// case — nothing writes it to the store, where the absence of words is
    /// still `nil`. It exists so the export's column is total, and a crunch of
    /// the file can group on it instead of special-casing null.
    static let noWords = "none"
    /// Words whose provenance the store does not record (a pre-`inputMethod`
    /// row). Distinct from `noWords`: there IS a reflection here.
    static let unknownInput = "unknown"

    /// One exported reach. Named `Row` rather than `Reach` so it never shadows
    /// the model inside this file — the two are one-to-one but not the same shape.
    struct Row: Codable {
        /// When the event happened. For an "after closing" row this is when
        /// the SESSION ENDED (the close fire carried in the notification),
        /// not when the user got around to replying — so the journal order is
        /// the order of the sessions the words describe (0087).
        let timestamp: Date
        let app: String
        /// The app's stable identity for grouping across a rename: the frozen
        /// catalog key where there is one (0091), else the scheme or bundle id,
        /// else the host for a web reach. Null for a grandfathered custom
        /// target that has none of them — group those by `app` (0093).
        let appKey: String?
        let text: String?          // the words; null when the reach carries none
        // 0071 added "buttons" (the guided drawer composed the sentence and it
        // was saved untouched). No `schemaVersion` bump: the field's shape is
        // unchanged and it was always a nullable string.
        /// "typed" | "spoken" | "buttons" | "mixed" | "none" | "unknown".
        /// Never null since schema 7: a reach with no words reads `noWords`.
        let inputMethod: String
        let wordCount: Int
        let trigger: String        // human-readable provenance (see triggerName)
        /// The machine axis for analysis (0087): "open" | "close" | "journal",
        /// from `Surface.eventClass`. An unknown surface from an older store
        /// exports "open", matching how every reader degrades.
        let event: String
        /// Did a reflection surface appear (true), or did the app slide open
        /// silently while paused or under a counting-only style (false)? The
        /// only record of that distinction, and unexportable until schema 7.
        let intercepted: Bool
        /// Does this row count as a reach, by the app's own single counting
        /// boundary (`MirrorStats.uncounted`)? False for journaling and for a
        /// session note written after closing, whose open was already counted
        /// at the time. **Sum `counted` rather than rows** and the file agrees
        /// with the mirror; nothing here is a second row for one open (0093).
        let counted: Bool
        let id: String             // stable across exports (the reach id)

        /// Written out by hand for one reason: synthesised `Codable` encodes a
        /// nil optional with `encodeIfPresent`, which OMITS the key. An
        /// analysis file wants a stable column set — `text` and `appKey` are
        /// the two that can be absent, and a reader should find them as
        /// explicit nulls rather than have to know they might be missing
        /// (0093). Everything else here is the memberwise default.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(timestamp, forKey: .timestamp)
            try c.encode(app, forKey: .app)
            try c.encode(appKey, forKey: .appKey)
            try c.encode(text, forKey: .text)
            try c.encode(inputMethod, forKey: .inputMethod)
            try c.encode(wordCount, forKey: .wordCount)
            try c.encode(trigger, forKey: .trigger)
            try c.encode(event, forKey: .event)
            try c.encode(intercepted, forKey: .intercepted)
            try c.encode(counted, forKey: .counted)
            try c.encode(id, forKey: .id)
        }
    }

    /// A tracked app and the stretches when it was actually being watched
    /// (0077's observation windows, 0093). The only genuinely NEW facts schema
    /// 8 adds: everything in `days` is derivable from these plus `reaches`.
    ///
    /// Untracked apps are here too. A removal closes the window but keeps the
    /// row and its history, so leaving them out would hide days that really
    /// were observed.
    struct App: Codable {
        let app: String
        /// Null for a grandfathered custom target with no frozen key (0091);
        /// join on `app` for those, exactly as in `Row`.
        let appKey: String?
        let periods: [Period]

        struct Period: Codable {
            let from: Date
            /// Null while the window is open.
            let to: Date?

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(from, forKey: .from)
                try c.encode(to, forKey: .to)   // explicit null, as everywhere here
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(app, forKey: .app)
            try c.encode(appKey, forKey: .appKey)
            try c.encode(periods, forKey: .periods)
        }
    }

    /// One row per app per day it was being watched — **including the days
    /// nothing happened** (0093). This block is redundant by design: it exists
    /// so the two mistakes that make a reach log misleading are impossible to
    /// make by accident.
    ///
    /// 1. **The denominator.** A day with no reaches is PRESENT, as a zero. A
    ///    day nobody was watching is ABSENT. So "missing" means exactly one
    ///    thing, where before a gap meant either "she did not reach for it" or
    ///    "it was not tracked yet" and no reader could tell.
    /// 2. **The counting rule.** `reaches` here is counted rows only, so
    ///    nobody has to know that journaling and after-closing notes are not
    ///    reaches. `reflections` is scoped the same way, which keeps it from
    ///    ever exceeding `reaches` on a day of pure journaling.
    ///
    /// Each app-and-day appears exactly ONCE. `apps` reports the raw windows,
    /// because a removal and a re-add are real events worth seeing, but the grid
    /// merges overlapping and touching ones into coverage first — see `merged`.
    ///
    /// Scope, stated because the invariant depends on it: this grid covers
    /// targets that HAVE observation windows. A counted reach on a target
    /// without one is in `reaches` and not here, and nothing invents a window
    /// for it. In practice that is the parked web interception (`safariExt`,
    /// never shipped to anyone) and any row whose 0077 window backfill came up
    /// empty — see `ReflectionsExportTests.testTheGridTotalsEqualTheRawLog`,
    /// which states the invariant in its true, scoped form.
    struct Day: Codable {
        /// Local calendar day in the payload's `timeZone`, `YYYY-MM-DD`.
        let date: String
        let app: String
        let appKey: String?
        let reaches: Int
        let reflections: Int
        /// True on a day the window opened or closed partway through, so an
        /// edge day reading low explains itself rather than looking like a dip.
        let partial: Bool

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(date, forKey: .date)
            try c.encode(app, forKey: .app)
            try c.encode(appKey, forKey: .appKey)
            try c.encode(reaches, forKey: .reaches)
            try c.encode(reflections, forKey: .reflections)
            try c.encode(partial, forKey: .partial)
        }
    }

    struct Payload: Codable {
        let schemaVersion: Int
        let exportedAt: Date
        /// The IANA zone the `days` grid was bucketed in, so the buckets are
        /// reproducible instead of silently depending on the exporting device.
        let timeZone: String
        let apps: [App]
        let days: [Day]
        let reaches: [Row]
    }

    /// What was written, so the share drawer can say what is in the file before
    /// it leaves the device (0093). Counted from the rows that actually went in,
    /// never from a second fetch: a number that disagrees with the file would be
    /// worse than no number.
    ///
    /// **`reaches` and `notes` split on the app's own counting boundary**, and
    /// the split is not cosmetic (0093 review). The file holds both kinds, so a
    /// summary that called every row a reach would contradict the mirror for any
    /// user who has ever journaled or answered an after-closing question — the
    /// exact confusion the row-level `counted` column exists to prevent.
    struct Written {
        let url: URL
        /// Rows that count as reaches (`counted == true`). This is the number
        /// the mirror shows for the same span.
        let reaches: Int
        /// Rows that are not reaches: journaling, and after-closing session
        /// notes whose open was already counted at the time.
        let notes: Int
        let withWords: Int
        let earliest: Date?
        let latest: Date?
        let bytes: Int

        /// Every row in the file.
        var rows: Int { reaches + notes }
    }

    private static var exportURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("impulse-mirror-export.json")
    }

    /// Remove the exported file once the share sheet closes (0054 review): the
    /// full-text JSON should not outlive its Face ID gated moment in tmp.
    static func cleanup() {
        try? FileManager.default.removeItem(at: exportURL)
    }

    @MainActor
    static func write(ctx: ModelContext,
                      now: Date = Date(),
                      calendar: Calendar = .current) -> Written? {
        // Unfiltered on purpose (0093): every stored reach, worded or not.
        // The journal and the digest filter — their job is to show the user
        // something — and this one's is to hand over what the store holds.
        // That includes web reflections the shipping UI can no longer reach,
        // for which this is the user's only remaining door (0086).
        let reaches = (try? ctx.fetch(FetchDescriptor<Reach>(
            sortBy: [SortDescriptor(\.at, order: .reverse)]))) ?? []

        let rows: [Row] = reaches.compactMap { r in
            // Never export the demo surfaces — neither DEBUG seed data nor
            // preview runs read as genuine entries (0054; aligned with the
            // corpus's demo exclusion in pass 2). 0072 removed a third,
            // `onboardingDemo`, with the flow that was its only writer.
            if r.surfaceKind == .demoSeed || r.surfaceKind == .preview { return nil }

            let words = (r.reflection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Row(
                timestamp: r.at,
                app: r.target?.displayName ?? r.webTarget?.displayName ?? "—",
                appKey: appKey(target: r.target, webTarget: r.webTarget),
                text: words.isEmpty ? nil : words,
                inputMethod: words.isEmpty ? noWords : (r.inputMethod ?? unknownInput),
                wordCount: words.isEmpty ? 0 : words.split(whereSeparator: \.isWhitespace).count,
                trigger: triggerName(r.surface),
                event: Surface(rawValue: r.surface)?.eventClass ?? "open",
                intercepted: r.intercepted,
                counted: !MirrorStats.uncounted.contains(r.surface),
                id: r.id.uuidString)
        }

        // The two derived blocks (0093). Built from the same `rows` the raw log
        // ships, in the same pass, which is the whole discipline behind
        // shipping a summary beside the facts: one source, one traversal, and
        // an invariant test that the totals agree.
        let apps = appBlocks(ctx: ctx)
        let days = dayGrid(rows: rows, apps: apps, calendar: calendar, now: now)

        // schemaVersion 7 (0093): the file is the whole reach log now, so the
        // payload's rows are `reaches`, not `reflections`, and wordless rows
        // are in it. New columns: `intercepted`, `counted`, `appKey`. Changed:
        // `inputMethod` is no longer nullable.
        // (6, 0087: rows gained `event`. 5, 0054: `opens` is gone — not a
        // metric we track — and so is `isSensitive`; sensitivity went flat, so
        // rows carry full text and the share action sits behind the app lock.)
        // schemaVersion 8 (0093): `apps` and `days` join the raw log, so a
        // reader cannot mistake an unobserved day for a quiet one. Purely
        // additive — `reaches` is byte-for-byte what 7 wrote, so anything
        // already reading it keeps working.
        let payload = Payload(schemaVersion: 8,
                              exportedAt: now,
                              timeZone: calendar.timeZone.identifier,
                              apps: apps,
                              days: days,
                              reaches: rows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return nil }
        let url = exportURL
        do { try data.write(to: url) } catch { return nil }
        // Rows are sorted newest first, so the ends of the array ARE the range.
        let counted = rows.filter(\.counted).count
        return Written(url: url,
                       reaches: counted,
                       notes: rows.count - counted,
                       withWords: rows.filter { $0.text != nil }.count,
                       earliest: rows.last?.timestamp,
                       latest: rows.first?.timestamp,
                       bytes: data.count)
    }

    /// Every app that was ever watched, with its windows. Untracked rows
    /// included: removal closes the window and keeps the history (0076), so
    /// dropping them would hide observed days.
    @MainActor
    private static func appBlocks(ctx: ModelContext) -> [App] {
        let targets = (try? ctx.fetch(FetchDescriptor<Target>(
            sortBy: [SortDescriptor(\.displayName)]))) ?? []
        return targets.compactMap { t in
            let periods = t.periods
                .sorted { $0.start < $1.start }
                .map { App.Period(from: $0.start, to: $0.end) }
            // No window, no coverage to claim, and nothing for the grid to
            // iterate. A target that was never opened for tracking (or whose
            // backfill found nothing) is simply not an observation.
            guard !periods.isEmpty else { return nil }
            return App(app: t.displayName, appKey: appKey(target: t), periods: periods)
        }
    }

    /// The daily grid: one row per app per observed day, zeros included.
    ///
    /// Counted rows only, which is what makes the grid safe to read alone — see
    /// `Day`. Days are bucketed in `calendar`'s zone, which the payload names.
    private static func dayGrid(rows: [Row], apps: [App],
                               calendar: Calendar, now: Date) -> [Day] {
        guard !apps.isEmpty else { return [] }

        // Index the counted rows by (app identity, day) in one pass.
        var reachesByKey: [String: Int] = [:]
        var reflectionsByKey: [String: Int] = [:]
        for row in rows where row.counted {
            let key = bucketKey(identity: row.appKey ?? row.app,
                                day: calendar.startOfDay(for: row.timestamp))
            reachesByKey[key, default: 0] += 1
            if row.text != nil { reflectionsByKey[key, default: 0] += 1 }
        }

        var out: [Day] = []
        for app in apps {
            let identity = app.appKey ?? app.app
            for (day, covered) in coverageByDay(app.periods, calendar: calendar, now: now)
                .sorted(by: { $0.key < $1.key }) {
                let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                let key = bucketKey(identity: identity, day: day)
                // Half a second of slack: these are summed `TimeInterval`s, and
                // the question is "was the whole day watched", not an exact
                // equality on floating point.
                let whole = next.timeIntervalSince(day)
                out.append(Day(date: dayStamp(day, calendar: calendar),
                               app: app.app,
                               appKey: app.appKey,
                               reaches: reachesByKey[key] ?? 0,
                               reflections: reflectionsByKey[key] ?? 0,
                               partial: covered < whole - 0.5))
            }
        }
        // Oldest first: the grid is read as a series, unlike the raw log.
        return out.sorted { ($0.date, $0.app) < ($1.date, $1.app) }
    }

    /// How much of each local day this app's windows actually covered, keyed by
    /// the day's start. Every day any window touches gets an entry, even at
    /// zero seconds, so a mirror added moments ago still appears.
    ///
    /// **Accumulating per day is what keeps a day from appearing twice** (0093
    /// review). The grid used to walk each period independently and emit a row
    /// per period per day, so a removal and a same-day re-add — one window
    /// ending at 10:00, the next starting at 14:00 — produced two rows for that
    /// date, each claiming the day's full reach count. The totals then exceeded
    /// the log they summarise and a `groupby(date).sum()` double-counted the
    /// date. (Merging the windows by TIME does not fix it: those two do not
    /// overlap, they collide on the calendar day. The first attempt at this fix
    /// made exactly that mistake and the test caught it.)
    ///
    /// Summing coverage also keeps `partial` honest in both directions: that
    /// re-add day really was unwatched for four hours, so it stays partial,
    /// while two windows that merely touch cover the whole day and it does not.
    ///
    /// Windows wholly in the future drop out: `now` is the clamp, and a span
    /// closing before it opens is not coverage.
    private static func coverageByDay(_ periods: [App.Period],
                                      calendar: Calendar,
                                      now: Date) -> [Date: TimeInterval] {
        var covered: [Date: TimeInterval] = [:]
        for period in periods {
            let close = min(period.to ?? now, now)
            guard close >= period.from else { continue }
            var day = calendar.startOfDay(for: period.from)
            let lastDay = calendar.startOfDay(for: close)
            while day <= lastDay {
                let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                let from = max(period.from, day)
                let to = min(close, next)
                // `+= 0` still inserts the key, which is the point: the day was
                // observed, for no measurable time.
                covered[day, default: 0] += max(0, to.timeIntervalSince(from))
                day = next
            }
        }
        return covered
    }

    private static func bucketKey(identity: String, day: Date) -> String {
        "\(identity)\u{1F}\(day.timeIntervalSince1970)"
    }

    private static func dayStamp(_ day: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The stable grouping key for an app, preferring the identity that survives
    /// a rename. Empty strings are not keys — a `Target` defaults `urlScheme` to
    /// `""` — so each candidate is checked for content.
    ///
    /// **One chain, used by both the raw rows and the `apps` block** (0093
    /// review). They were two chains that agreed by eye and not by
    /// construction: this one filtered empties and the other did not, so a
    /// target with an empty `bundleIdentifier` keyed as `""` on one side and by
    /// display name on the other, and its whole grid read zero while its rows
    /// sat in the log.
    private static func appKey(target: Target?, webTarget: WebTarget? = nil) -> String? {
        let candidates = [target?.catalogKey,
                          target?.urlScheme,
                          target?.bundleIdentifier,
                          webTarget?.host]
        return candidates.compactMap { $0 }.first { !$0.isEmpty }
    }

    /// Human-readable rendering of `Reach.surface`, so the export reads plainly.
    /// Exhaustive over the typed vocabulary (0054); an unknown string from an
    /// older store falls through as itself rather than trapping.
    private static func triggerName(_ surface: String) -> String {
        guard let kind = Surface(rawValue: surface) else {
            return surface.isEmpty ? "unknown" : surface
        }
        switch kind {
        case .appIntent:                    return "reached for app"
        case .manual:                       return "self-started"
        case .closeIntent:                  return "after closing"
        case .deepLink:                     return "deep link"
        case .safariExt:                    return "website"
        case .macAppOpen:                   return "app open"
        case .preview:                      return "preview"
        case .demoSeed:                     return "demo"   // filtered out above; belt and braces
        }
    }
}
