import XCTest
import SwiftData
@testable import ImpulseMirror

/// The export's completeness contract (0093). The file went from
/// reflection-centric to reach-centric, and the promise it now makes is that
/// what a user crunches is what the store holds: every reach, worded or not,
/// with the two columns that make a wordless row legible (`intercepted`,
/// `counted`) and nothing redacted.
final class ReflectionsExportTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_756_000_000)

    /// The regression this file exists for: the old predicate kept only rows
    /// with words, so a skipped intercept and a paused slide-through — the
    /// denominator of every rate a user would want to compute — were absent.
    @MainActor
    func testAWordlessReachExports() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "wanted a break"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-500),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-400),
                         surface: Surface.appIntent.rawValue, intercepted: false))
        try ctx.save()

        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 3, "a reach without words is still a reach")

        XCTAssertTrue(rows.allSatisfy { $0["text"] != nil },
                      "every row carries the key; absence is an explicit null")
        let wordless = rows.filter { $0["text"] is NSNull }
        XCTAssertEqual(wordless.count, 2)
        for row in wordless {
            XCTAssertEqual(row["inputMethod"] as? String, ReflectionsExport.noWords,
                           "the column is total: no words reads as a value, not null")
            XCTAssertEqual(row["wordCount"] as? Int, 0)
        }

        let slidThrough = try XCTUnwrap(rows.first {
            ($0["intercepted"] as? Bool) == false
        })
        XCTAssertEqual(slidThrough["inputMethod"] as? String, ReflectionsExport.noWords,
                       "a paused slide-through shows no screen, so there are no words")
    }

    /// An empty string is not words. It trims to nothing and exports as a null
    /// `text`, the same as a row that was never answered — the export stopped
    /// filtering on `!= ""` but did not stop trimming.
    @MainActor
    func testAnEmptyReflectionExportsAsNoWords() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now, surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: "   "))
        try ctx.save()

        let row = try XCTUnwrap(try export(ctx).first)
        XCTAssertTrue(row["text"] is NSNull)
        XCTAssertEqual(row["inputMethod"] as? String, ReflectionsExport.noWords)
    }

    /// The double-counting answer (0093). Rows are never dropped for it —
    /// a session note carries real words — so the file marks them instead,
    /// using the app's one counting boundary. Sum `counted` and the export
    /// agrees with the mirror.
    @MainActor
    func testCountedMarksTheNonReachRows() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-900),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.manual.rawValue, intercepted: true,
                         reflection: "just writing"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-300),
                         surface: Surface.closeIntent.rawValue, intercepted: true,
                         reflection: "stayed longer than I meant to"))
        try ctx.save()

        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 3, "a note is kept, not dropped")
        let counted = rows.filter { ($0["counted"] as? Bool) == true }
        XCTAssertEqual(counted.count, 1)
        XCTAssertEqual(counted.first?["trigger"] as? String, "reached for app")

        let byTrigger = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (String, Bool)? in
            guard let t = row["trigger"] as? String, let c = row["counted"] as? Bool
            else { return nil }
            return (t, c)
        })
        XCTAssertEqual(byTrigger["self-started"], false)
        XCTAssertEqual(byTrigger["after closing"], false,
                       "the session's open was already counted at the time")
    }

    /// The DEBUG fabrications stay out. They are the only withheld rows, and
    /// they are not the user's data — unlike anything they wrote, which is
    /// exported in full (sensitivity went flat in 0054).
    @MainActor
    func testDemoSurfacesAreTheOnlyExclusion() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-900),
                         surface: Surface.demoSeed.rawValue, intercepted: true,
                         reflection: "seeded"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.preview.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-300),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "the real one"))
        try ctx.save()

        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?["text"] as? String, "the real one")
    }

    /// Grouping survives a rename: the catalog key is the frozen identity
    /// (0091), so an analysis keyed on `appKey` does not split a target in two
    /// when its display name changes.
    @MainActor
    func testAppKeyCarriesTheFrozenIdentity() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        target.catalogKey = "instagram"
        ctx.insert(Reach(target: target, at: now, surface: Surface.appIntent.rawValue,
                         intercepted: true))
        try ctx.save()

        let row = try XCTUnwrap(try export(ctx).first)
        XCTAssertEqual(row["appKey"] as? String, "instagram")
        XCTAssertEqual(row["app"] as? String, "Instagram")
    }

    /// The tripwire for the hand-written encoder (0093 review). `Row.encode(to:)`
    /// is written out by hand so `text` and `appKey` emit explicit nulls rather
    /// than vanishing, and the cost of that is a column the compiler no longer
    /// checks: add a field to `Row`, forget the `encode` line, and it is simply
    /// absent from every export with nothing failing. This pins the exact key
    /// set, so adding a column means updating this list on purpose.
    @MainActor
    func testTheColumnSetIsExactlyThis() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now, surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: "wanted a break",
                         inputMethod: InputMethod.typed.rawValue))
        // And a wordless row on a target with no stable identity at all — a
        // grandfathered custom one. The two nullable columns must be PRESENT as
        // nulls here, which is the whole reason the encoder is hand-written.
        let bareTarget = Target(displayName: "Custom", urlScheme: "", sortOrder: 1)
        ctx.insert(bareTarget)
        ctx.insert(Reach(target: bareTarget, at: now.addingTimeInterval(-60),
                         surface: Surface.appIntent.rawValue, intercepted: false))
        try ctx.save()

        let expected: Set<String> = ["timestamp", "app", "appKey", "text", "inputMethod",
                                     "wordCount", "trigger", "event", "intercepted",
                                     "counted", "id"]
        let rows = try export(ctx)
        XCTAssertEqual(rows.count, 2)
        for row in rows {
            XCTAssertEqual(Set(row.keys), expected,
                           "every row carries every column, nulls included")
        }

        let bare = try XCTUnwrap(rows.first { ($0["intercepted"] as? Bool) == false })
        XCTAssertTrue(bare["appKey"] is NSNull, "no catalog key, scheme, or bundle id")
        XCTAssertTrue(bare["text"] is NSNull)
    }

    /// The drawer's manifest (0093). `Written` is what the export sheet says
    /// out loud before the file leaves the device, so its counts must be the
    /// rows that actually went in — a number that disagreed with the file would
    /// be worse than no number at all.
    @MainActor
    func testTheSummaryDescribesWhatWasWritten() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        let oldest = now.addingTimeInterval(-9 * 86_400)
        let newest = now.addingTimeInterval(-3_600)
        ctx.insert(Reach(target: target, at: oldest, surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: "wanted a break",
                         inputMethod: InputMethod.typed.rawValue))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-5 * 86_400),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: newest, surface: Surface.appIntent.rawValue,
                         intercepted: false))
        // Excluded from the file, so it must be excluded from the counts too.
        ctx.insert(Reach(target: target, at: newest.addingTimeInterval(60),
                         surface: Surface.demoSeed.rawValue, intercepted: true,
                         reflection: "seeded"))
        try ctx.save()

        let written = try XCTUnwrap(ReflectionsExport.write(ctx: ctx))
        defer { ReflectionsExport.cleanup() }

        XCTAssertEqual(written.reaches, 3, "the demo row is in neither the file nor the count")
        XCTAssertEqual(written.notes, 0)
        XCTAssertEqual(written.rows, 3)
        XCTAssertEqual(written.withWords, 1)
        XCTAssertEqual(written.earliest?.timeIntervalSince1970 ?? 0,
                       oldest.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(written.latest?.timeIntervalSince1970 ?? 0,
                       newest.timeIntervalSince1970, accuracy: 1)

        let onDisk = try XCTUnwrap(try FileManager.default
            .attributesOfItem(atPath: written.url.path)[.size] as? Int)
        XCTAssertEqual(written.bytes, onDisk, "the size quoted is the size written")
    }

    /// The split the drawer reads (0093 review). A summary that called every row
    /// a reach would contradict the mirror for anyone who has journaled or
    /// answered an after-closing question, which is the whole reason the rows
    /// carry `counted` at all.
    @MainActor
    func testTheSummarySplitsReachesFromNotes() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-900),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-600),
                         surface: Surface.manual.rawValue, intercepted: true,
                         reflection: "just writing"))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-300),
                         surface: Surface.closeIntent.rawValue, intercepted: true,
                         reflection: "stayed longer than I meant to"))
        try ctx.save()

        let written = try XCTUnwrap(ReflectionsExport.write(ctx: ctx))
        defer { ReflectionsExport.cleanup() }

        XCTAssertEqual(written.rows, 3, "all three are in the file")
        XCTAssertEqual(written.reaches, 1,
                       "the number the mirror shows, not the row count")
        XCTAssertEqual(written.notes, 2)
        XCTAssertEqual(written.withWords, 2)
    }

    /// An empty store still writes a file (the drawer handles the zero case in
    /// copy), and the summary says zero rather than guessing.
    @MainActor
    func testAnEmptyStoreSummarisesAsNothing() throws {
        let written = try XCTUnwrap(ReflectionsExport.write(ctx: makeContext()))
        defer { ReflectionsExport.cleanup() }
        XCTAssertEqual(written.reaches, 0)
        XCTAssertEqual(written.notes, 0)
        XCTAssertEqual(written.rows, 0)
        XCTAssertEqual(written.withWords, 0)
        XCTAssertNil(written.earliest)
        XCTAssertNil(written.latest)
    }

    /// The drawer's date span (0093). Pinned in en_US and en_GB so the locale
    /// ordering is a fact rather than a hope, and pinned across a year boundary
    /// so the year rule cannot quietly regress.
    func testTheSpanReadsInTheReadersDateOrder() {
        let cal = Calendar(identifier: .gregorian)
        let march = date(2026, 3, 3)
        let october = date(2026, 10, 6)
        let now = date(2026, 10, 6)

        XCTAssertEqual(ExportDataSheet.spanLine(earliest: march, latest: october,
                                                now: now, calendar: cal,
                                                locale: Locale(identifier: "en_US"),
                                                timeZone: .gmt),
                       "From March 3 to October 6.")
        XCTAssertEqual(ExportDataSheet.spanLine(earliest: march, latest: october,
                                                now: now, calendar: cal,
                                                locale: Locale(identifier: "en_GB"),
                                                timeZone: .gmt),
                       "From 3 March to 6 October.")
    }

    func testASingleDaySaysOnRatherThanFromAndTo() {
        let cal = Calendar(identifier: .gregorian)
        let day = date(2026, 3, 3)
        XCTAssertEqual(ExportDataSheet.spanLine(earliest: day, latest: day,
                                                now: date(2026, 10, 6), calendar: cal,
                                                locale: Locale(identifier: "en_US"),
                                                timeZone: .gmt),
                       "All on March 3.")
    }

    /// Years appear when they carry information: a span that crosses one, and a
    /// span that sits wholly in a year that is not this one.
    func testTheYearAppearsWhenItIsLoadBearing() {
        let cal = Calendar(identifier: .gregorian)
        let now = date(2026, 10, 6)
        let us = Locale(identifier: "en_US")

        XCTAssertEqual(ExportDataSheet.spanLine(earliest: date(2025, 11, 2),
                                                latest: date(2026, 2, 14),
                                                now: now, calendar: cal, locale: us,
                                                timeZone: .gmt),
                       "From November 2, 2025 to February 14, 2026.")

        XCTAssertEqual(ExportDataSheet.spanLine(earliest: date(2025, 3, 3),
                                                latest: date(2025, 10, 6),
                                                now: now, calendar: cal, locale: us,
                                                timeZone: .gmt),
                       "From March 3, 2025 to October 6, 2025.",
                       "a log that ended last year must not read as this year's")

        XCTAssertNil(ExportDataSheet.spanLine(earliest: nil, latest: now))
    }

    /// Dates are built in UTC and every assertion renders in UTC (0093 review),
    /// so the suite says the same thing in Berlin, Auckland and on a hosted
    /// runner. Before this, noon UTC rendered as the next day past UTC+12.
    // MARK: - The derived blocks (schema 8)

    /// **The invariant that matters** (0093). `days` is redundant by design, so
    /// the one way it can hurt is by disagreeing with the log it summarises. If
    /// this ever fails, the file lies to whoever reads only the grid.
    @MainActor
    func testTheGridTotalsEqualTheRawLog() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        let start = date(2026, 3, 1)
        track(target, in: ctx, from: start)

        // A spread of reaches, some worded, over several days, plus the two
        // kinds of row the grid must NOT count.
        for day in 0..<10 {
            for n in 0..<(day % 4) {
                ctx.insert(Reach(target: target,
                                 at: start.addingTimeInterval(Double(day) * 86_400 + Double(n) * 3_600 + 3_600),
                                 surface: Surface.appIntent.rawValue, intercepted: true,
                                 reflection: n == 0 ? "wanted a break" : nil,
                                 inputMethod: n == 0 ? InputMethod.typed.rawValue : nil))
            }
        }
        ctx.insert(Reach(target: target, at: start.addingTimeInterval(3 * 86_400),
                         surface: Surface.manual.rawValue, intercepted: true,
                         reflection: "journalling"))
        ctx.insert(Reach(target: target, at: start.addingTimeInterval(4 * 86_400),
                         surface: Surface.closeIntent.rawValue, intercepted: true,
                         reflection: "stayed too long"))
        try ctx.save()

        let payload = try export(ctx, now: date(2026, 3, 11))
        let rows = try XCTUnwrap(payload["reaches"] as? [[String: Any]])
        let days = try XCTUnwrap(payload["days"] as? [[String: Any]])

        let countedRows = rows.filter { ($0["counted"] as? Bool) == true }
        let gridReaches = days.reduce(0) { $0 + (($1["reaches"] as? Int) ?? 0) }
        XCTAssertEqual(gridReaches, countedRows.count,
                       "the grid's reaches must be exactly the log's counted rows")

        let countedWithWords = countedRows.filter { !($0["text"] is NSNull) }
        let gridReflections = days.reduce(0) { $0 + (($1["reflections"] as? Int) ?? 0) }
        XCTAssertEqual(gridReflections, countedWithWords.count,
                       "and its reflections exactly the counted rows that carry words")

        // The uncounted pair is in the file but in neither grid total.
        XCTAssertEqual(rows.count, countedRows.count + 2)

        // A reflections count can never exceed the reaches it sits beside.
        for day in days {
            let r = (day["reaches"] as? Int) ?? 0
            let w = (day["reflections"] as? Int) ?? 0
            XCTAssertLessThanOrEqual(w, r, "\(day)")
        }
    }

    /// The denominator, which is the whole reason the block exists: an observed
    /// day with nothing on it is PRESENT as a zero, and a day before tracking
    /// began is ABSENT. So a gap means exactly one thing.
    @MainActor
    func testObservedSilenceIsAZeroAndTheUnobservedIsAbsent() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        track(target, in: ctx, from: date(2026, 3, 10))
        ctx.insert(Reach(target: target, at: date(2026, 3, 12).addingTimeInterval(3_600),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        try ctx.save()

        let days = try XCTUnwrap(
            try export(ctx, now: date(2026, 3, 13))["days"] as? [[String: Any]])
        let byDate = Dictionary(uniqueKeysWithValues: days.compactMap { d -> (String, Int)? in
            guard let date = d["date"] as? String, let n = d["reaches"] as? Int
            else { return nil }
            return (date, n)
        })

        XCTAssertNil(byDate["2026-03-09"], "nobody was watching the day before tracking")
        XCTAssertEqual(byDate["2026-03-10"], 0, "observed and silent is a zero, not a gap")
        XCTAssertEqual(byDate["2026-03-11"], 0)
        XCTAssertEqual(byDate["2026-03-12"], 1)
        XCTAssertEqual(byDate["2026-03-13"], 0, "today is observed, even this early in it")
        XCTAssertNil(byDate["2026-03-14"], "and the grid never claims tomorrow")
    }

    /// A removal gap is a hole in the grid, not a stretch of zeros: those days
    /// genuinely were not observed.
    @MainActor
    func testARemovalGapIsAbsentRatherThanZero() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        track(target, in: ctx, from: date(2026, 3, 1), to: date(2026, 3, 4))
        track(target, in: ctx, from: date(2026, 3, 8))
        try ctx.save()

        let payload = try export(ctx, now: date(2026, 3, 9))
        let days = try XCTUnwrap(payload["days"] as? [[String: Any]])
        let dates = Set(days.compactMap { $0["date"] as? String })

        XCTAssertTrue(dates.contains("2026-03-03"))
        XCTAssertFalse(dates.contains("2026-03-05"), "removed: nobody was watching")
        XCTAssertFalse(dates.contains("2026-03-06"))
        XCTAssertTrue(dates.contains("2026-03-08"))

        // And the windows themselves are stated, so a reader who wants exact
        // coverage does not have to infer it from the grid.
        let apps = try XCTUnwrap(payload["apps"] as? [[String: Any]])
        let periods = try XCTUnwrap(apps.first?["periods"] as? [[String: Any]])
        XCTAssertEqual(periods.count, 2)
        XCTAssertFalse(periods[0]["to"] is NSNull, "the closed window has an end")
        XCTAssertTrue(periods[1]["to"] is NSNull, "the open one reads null")
    }

    /// An edge day reading low should say why rather than looking like a dip.
    @MainActor
    func testTheEdgeDaysOfAWindowAreFlaggedPartial() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        // `date` already returns noon, so day one is half observed. (Adding
        // 43_200 here landed on midnight the 2nd and the window simply began a
        // day later, which is what the first run of this test actually proved.)
        track(target, in: ctx, from: date(2026, 3, 1))
        try ctx.save()

        let days = try XCTUnwrap(
            try export(ctx, now: date(2026, 3, 4))["days"] as? [[String: Any]])
        let partial = Dictionary(uniqueKeysWithValues: days.compactMap { d -> (String, Bool)? in
            guard let date = d["date"] as? String, let p = d["partial"] as? Bool
            else { return nil }
            return (date, p)
        })
        XCTAssertEqual(partial["2026-03-01"], true, "started at noon")
        XCTAssertEqual(partial["2026-03-02"], false, "a whole day")
        XCTAssertEqual(partial["2026-03-04"], true, "today is still running")
    }

    /// The payload names the zone it bucketed in, so the buckets are
    /// reproducible rather than a property of the exporting device.
    @MainActor
    func testThePayloadNamesItsTimeZone() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        track(target, in: ctx, from: date(2026, 3, 1))
        try ctx.save()
        let payload = try export(ctx, now: date(2026, 3, 2))
        XCTAssertEqual(payload["timeZone"] as? String, "GMT")
    }

    /// A target nobody ever tracked has no window, so it claims no coverage and
    /// contributes no rows.
    @MainActor
    func testATargetWithNoWindowClaimsNoDays() throws {
        let ctx = makeContext()
        _ = try seedTarget(ctx)   // seeded without a period on purpose
        try ctx.save()
        let payload = try export(ctx, now: date(2026, 3, 2))
        XCTAssertEqual((payload["apps"] as? [[String: Any]])?.count, 0)
        XCTAssertEqual((payload["days"] as? [[String: Any]])?.count, 0)
    }

    /// The bug the first version of the grid shipped with (0093 review): a
    /// removal and a same-day re-add made the shared day appear twice, each row
    /// claiming that day's reaches, so the totals exceeded the log. The earlier
    /// invariant test missed it by re-adding four days later.
    @MainActor
    func testASameDayReAddDoesNotDuplicateTheDay() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        track(target, in: ctx, from: hour(2026, 3, 1, 9), to: hour(2026, 3, 4, 10))
        track(target, in: ctx, from: hour(2026, 3, 4, 14))
        ctx.insert(Reach(target: target, at: hour(2026, 3, 4, 15),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "one reach on the 4th",
                         inputMethod: InputMethod.typed.rawValue))
        try ctx.save()

        let payload = try export(ctx, now: hour(2026, 3, 5, 12))
        let days = try XCTUnwrap(payload["days"] as? [[String: Any]])
        let rows = try XCTUnwrap(payload["reaches"] as? [[String: Any]])

        let fourths = days.filter { ($0["date"] as? String) == "2026-03-04" }
        XCTAssertEqual(fourths.count, 1, "one app, one day, one row")
        XCTAssertEqual(fourths.first?["reaches"] as? Int, 1)
        XCTAssertEqual(fourths.first?["partial"] as? Bool, true,
                       "and it stays partial: nobody was watching 10:00 to 14:00")

        let gridTotal = days.reduce(0) { $0 + (($1["reaches"] as? Int) ?? 0) }
        XCTAssertEqual(gridTotal, rows.filter { ($0["counted"] as? Bool) == true }.count,
                       "the totals still agree across a re-add")

        // Every (date, app) pair is unique, which is what makes a naive
        // groupby over this block correct.
        let pairs = days.compactMap { d -> String? in
            guard let date = d["date"] as? String, let app = d["app"] as? String
            else { return nil }
            return "\(date)|\(app)"
        }
        XCTAssertEqual(Set(pairs).count, pairs.count, "no duplicated app-and-day")

        // And the raw windows are still both reported: a removal and a re-add
        // are real events, even though coverage merges them.
        let apps = try XCTUnwrap(payload["apps"] as? [[String: Any]])
        XCTAssertEqual((apps.first?["periods"] as? [[String: Any]])?.count, 2)
    }

    /// The other direction of the same logic: windows that merely touch leave no
    /// gap, so their shared day is covered and not an edge.
    @MainActor
    func testTouchingWindowsCoverTheWholeDay() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        track(target, in: ctx, from: hour(2026, 3, 1, 0), to: hour(2026, 3, 2, 10))
        track(target, in: ctx, from: hour(2026, 3, 2, 10))
        try ctx.save()

        let days = try XCTUnwrap(
            try export(ctx, now: hour(2026, 3, 4, 12))["days"] as? [[String: Any]])
        let second = try XCTUnwrap(days.first { ($0["date"] as? String) == "2026-03-02" })
        XCTAssertEqual(second["partial"] as? Bool, false,
                       "removed and re-added in the same instant is still a whole day")
        XCTAssertEqual(days.filter { ($0["date"] as? String) == "2026-03-02" }.count, 1)
    }

    /// The scoped invariant, stated honestly (0093 review): a counted reach on a
    /// target with no observation window is in the log and NOT in the grid,
    /// because nothing invents coverage for it. Docs used to claim the
    /// unscoped form, which is false on such a store.
    @MainActor
    func testACountedReachWithNoWindowIsLoggedButNotGridded() throws {
        let ctx = makeContext()
        let windowed = try seedTarget(ctx)
        track(windowed, in: ctx, from: date(2026, 3, 1))
        ctx.insert(Reach(target: windowed, at: date(2026, 3, 2),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        // Tracked, reached for, but its window backfill came up empty.
        let windowless = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 1)
        windowless.catalogKey = "reddit"
        ctx.insert(windowless)
        ctx.insert(Reach(target: windowless, at: date(2026, 3, 2),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        try ctx.save()

        let payload = try export(ctx, now: date(2026, 3, 3))
        let rows = try XCTUnwrap(payload["reaches"] as? [[String: Any]])
        let days = try XCTUnwrap(payload["days"] as? [[String: Any]])
        let apps = try XCTUnwrap(payload["apps"] as? [[String: Any]])

        XCTAssertEqual(rows.count, 2, "both reaches are in the log")
        XCTAssertEqual(apps.count, 1, "only the windowed app claims coverage")
        XCTAssertFalse(days.contains { ($0["app"] as? String) == "Reddit" })

        let gridTotal = days.reduce(0) { $0 + (($1["reaches"] as? Int) ?? 0) }
        XCTAssertEqual(gridTotal, 1, "the windowless reach is out of scope, not lost")
    }

    /// One key chain for the log and the grid (0093 review). Two chains that
    /// disagreed keyed a target as "" on one side and by name on the other, and
    /// its whole grid read zero while its rows sat in the log.
    @MainActor
    func testAnAppWithNoStableKeyStillJoinsToItsDays() throws {
        let ctx = makeContext()
        // No catalog key, no scheme, an EMPTY bundle id: nothing to key on, so
        // both sides must fall back to the display name and still meet.
        let target = Target(displayName: "Hand Rolled", urlScheme: "", sortOrder: 0)
        target.bundleIdentifier = ""
        ctx.insert(target)
        track(target, in: ctx, from: date(2026, 3, 1))
        ctx.insert(Reach(target: target, at: date(2026, 3, 2),
                         surface: Surface.appIntent.rawValue, intercepted: true))
        try ctx.save()

        let payload = try export(ctx, now: date(2026, 3, 3))
        let days = try XCTUnwrap(payload["days"] as? [[String: Any]])
        let second = try XCTUnwrap(days.first { ($0["date"] as? String) == "2026-03-02" })
        XCTAssertEqual(second["reaches"] as? Int, 1,
                       "the row and the grid agreed on the app's identity")
        XCTAssertTrue(second["appKey"] is NSNull, "there is no stable key to report")
    }

    private func hour(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func track(_ target: Target, in ctx: ModelContext,
                       from: Date, to: Date? = nil) {
        let period = TrackingPeriod(start: from, end: to, target: target)
        ctx.insert(period)
    }

    // MARK: - The drawer's copy

    /// The manifest, pinned (0093). It is user-facing copy, so it gets a golden
    /// and the house lint rather than a look at a screenshot.
    func testTheManifestReadsAsTheDrawerShowsIt() {
        let lines = ExportDataSheet.lines(
            for: written(reaches: 1_203, notes: 81, withWords: 412,
                         earliest: date(2026, 3, 3), latest: date(2026, 10, 6),
                         bytes: 419_430),
            now: date(2026, 10, 6), calendar: Calendar(identifier: .gregorian),
            locale: Locale(identifier: "en_US"), timeZone: .gmt)
        XCTAssertEqual(lines, ["1,203 reaches.",
                               "81 notes and journal entries.",
                               "412 have reflections.",
                               "From March 3 to October 6.",
                               "419 kB of JSON, in one file."])
    }

    /// No notes, no notes line: a user who has never journaled is not told
    /// about a kind of row they do not have.
    func testTheNotesLineIsAbsentWithoutNotes() {
        let lines = ExportDataSheet.lines(
            for: written(reaches: 4, notes: 0, withWords: 1,
                         earliest: date(2026, 3, 3), latest: date(2026, 3, 3),
                         bytes: 2_048),
            now: date(2026, 3, 4), calendar: Calendar(identifier: .gregorian),
            locale: Locale(identifier: "en_US"), timeZone: .gmt)
        XCTAssertFalse(lines.contains { $0.contains("journal") })
        XCTAssertEqual(lines.first, "4 reaches.")
        XCTAssertTrue(lines.contains("1 has a reflection."))
        XCTAssertTrue(lines.contains("All on March 3."))
    }

    /// The zero case says so plainly and names no numbers. The drawer hides the
    /// verb here, since there is nothing to hand over.
    func testAnEmptyStoreGetsPlainLinesAndNoNumbers() {
        let lines = ExportDataSheet.lines(for: written(reaches: 0, notes: 0,
                                                       withWords: 0, earliest: nil,
                                                       latest: nil, bytes: 64))
        XCTAssertEqual(lines, ["There is nothing to export yet.",
                               "Once you reach for a tracked app, it will be in here."])
    }

    /// The house rule, applied to this drawer the way `GuidedReflectionTests`
    /// applies it to the guided clauses: no em dashes in user-facing copy.
    func testEveryManifestLineIsLintClean() {
        let shapes = [written(reaches: 1_203, notes: 81, withWords: 412,
                              earliest: date(2025, 3, 3), latest: date(2026, 10, 6),
                              bytes: 419_430),
                      written(reaches: 1, notes: 1, withWords: 1,
                              earliest: date(2026, 3, 3), latest: date(2026, 3, 3),
                              bytes: 512),
                      written(reaches: 0, notes: 0, withWords: 0,
                              earliest: nil, latest: nil, bytes: 64)]
        for shape in shapes {
            for line in ExportDataSheet.lines(for: shape, now: date(2026, 10, 6),
                                              calendar: Calendar(identifier: .gregorian),
                                              locale: Locale(identifier: "en_US"),
                                              timeZone: .gmt) {
                XCTAssertFalse(line.contains(ReviewLint.emDash),
                               "em dash in \"\(line)\"")
                let lowered = line.lowercased()
                for phrase in ReviewLint.bannedPhrases {
                    XCTAssertFalse(lowered.contains(phrase),
                                   "banned phrase \"\(phrase)\" in \"\(line)\"")
                }
            }
        }
    }

    private func written(reaches: Int, notes: Int, withWords: Int,
                         earliest: Date?, latest: Date?,
                         bytes: Int) -> ReflectionsExport.Written {
        ReflectionsExport.Written(url: URL(fileURLWithPath: "/dev/null"),
                                  reaches: reaches, notes: notes,
                                  withWords: withWords, earliest: earliest,
                                  latest: latest, bytes: bytes)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    // MARK: - Helpers

    @MainActor
    private func export(_ ctx: ModelContext) throws -> [[String: Any]] {
        try XCTUnwrap(try payload(ctx)["reaches"] as? [[String: Any]])
    }

    /// The whole payload, bucketed in UTC so the `days` grid asserts the same
    /// dates wherever the suite runs (the 0093 review lesson, applied here from
    /// the start).
    @MainActor
    private func export(_ ctx: ModelContext, now: Date) throws -> [String: Any] {
        try payload(ctx, now: now)
    }

    @MainActor
    private func payload(_ ctx: ModelContext,
                         now: Date = Date()) throws -> [String: Any] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        let url = try XCTUnwrap(
            ReflectionsExport.write(ctx: ctx, now: now, calendar: cal)).url
        defer { ReflectionsExport.cleanup() }
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(json["schemaVersion"] as? Int, 8)
        return json
    }

    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @MainActor
    private func seedTarget(_ ctx: ModelContext, name: String = "Instagram") throws -> Target {
        let target = Target(displayName: name, urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)
        try ctx.save()
        return target
    }
}
