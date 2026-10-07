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
        let url = try XCTUnwrap(ReflectionsExport.write(ctx: ctx)).url
        defer { ReflectionsExport.cleanup() }
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(json["schemaVersion"] as? Int, 7)
        return try XCTUnwrap(json["reaches"] as? [[String: Any]])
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
