import XCTest
@testable import ImpulseMirror

/// WP3 metrics edges (0078 finding 5, pinned): the midnight-spanning late
/// band, the 02–05 band gap, σ=0 z-scores, the declared half-week trend
/// split, pile validation, and the sort→cluster aggregation. The label
/// mirror sync-checks against `Packs/taxonomy.json` — the single source of
/// truth (the `StudyContractsTests` pattern).
final class StudyMetricsTests: XCTestCase {

    // MARK: Label mirror

    func testClusterLabelsMirrorTaxonomyJSON() throws {
        struct Entry: Decodable { let id: String; let label: String }
        struct Family: Decodable { let extra: [Entry] }
        struct Taxonomy: Decodable {
            let core: [Entry]
            let families: [String: Family]
        }
        let tax = try JSONDecoder().decode(
            Taxonomy.self,
            from: Data(contentsOf: StudyTestData.repoURL("Packs/taxonomy.json")))
        var fileLabels: [String: String] = [:]
        for e in tax.core { fileLabels[e.id] = e.label }
        for f in tax.families.values { for e in f.extra { fileLabels[e.id] = e.label } }

        var mirror: [String: String] = [:]
        for id in ClusterID.allCases {
            if let label = id.label { mirror[id.rawValue] = label }
        }
        XCTAssertEqual(mirror, fileLabels)
        XCTAssertNil(ClusterID.unclassified.label,
                     "unclassified never enters a sentence, labels included")
    }

    // MARK: Hour bands

    func testLateBandSpansMidnight() {
        XCTAssertEqual(HourBand.band(forHour: 22), .late)
        XCTAssertEqual(HourBand.band(forHour: 23), .late)
        XCTAssertEqual(HourBand.band(forHour: 0), .late)
        XCTAssertEqual(HourBand.band(forHour: 1), .late)
        XCTAssertEqual(HourBand.band(forHour: 5), .morning)
        XCTAssertEqual(HourBand.band(forHour: 10), .morning)
        XCTAssertEqual(HourBand.band(forHour: 11), .work)
        XCTAssertEqual(HourBand.band(forHour: 16), .work)
        XCTAssertEqual(HourBand.band(forHour: 17), .evening)
        XCTAssertEqual(HourBand.band(forHour: 21), .evening)
    }

    func testGapHoursBelongToNoBand() {
        XCTAssertNil(HourBand.band(forHour: 2))
        XCTAssertNil(HourBand.band(forHour: 3))
        XCTAssertNil(HourBand.band(forHour: 4))

        // A week living entirely in the gap: totals count, bands stay empty.
        let week = StudyTestData.week(reaches: [
            StudyTestData.reach(1, day: 0, "2:30"),
            StudyTestData.reach(2, day: 1, "3:00"),
            StudyTestData.reach(3, day: 2, "4:59"),
        ])
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.reachesTotal, 3)
        XCTAssertTrue(m.bandCounts.isEmpty)
        XCTAssertNil(m.peakBand)
    }

    func testMidnightReachLandsInLateBandAndItsOwnDay() {
        let week = StudyTestData.week(reaches: [
            StudyTestData.reach(1, day: 3, "0:15"),   // Thursday 12:15 AM
        ])
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.bandCounts[.late], 1)
        XCTAssertEqual(m.byDay[3], 1, "wall-clock day, no timezone shift")
    }

    // MARK: z-scores

    func testZeroVarianceWeekHasAllZeroZScores() {
        var reaches: [WeekInstance.Reach] = []
        for day in 0..<7 {
            reaches.append(StudyTestData.reach(day + 1, day: day, "12:00"))
        }
        let m = StudyMetrics(week: StudyTestData.week(reaches: reaches))
        XCTAssertEqual(m.dayZScores, [Double](repeating: 0, count: 7))
    }

    func testEmptyWeekIsAllZeros() {
        let m = StudyMetrics(week: StudyTestData.week(reaches: []))
        XCTAssertEqual(m.dayZScores, [Double](repeating: 0, count: 7))
        XCTAssertEqual(m.skipRate, 0)
        XCTAssertNil(m.peakHour)
        XCTAssertNil(m.topCluster)
    }

    // MARK: Trend split (declared: days 0–2 vs 4–6, day 3 excluded)

    func testHalfWeekSplitExcludesTheMiddleDay() {
        var reaches: [WeekInstance.Reach] = []
        var n = 0
        let perDay = [1, 2, 3, 100, 4, 5, 6]
        for (day, count) in perDay.enumerated() {
            for _ in 0..<count {
                n += 1
                reaches.append(StudyTestData.reach(n, day: day, "12:00"))
            }
        }
        let m = StudyMetrics(week: StudyTestData.week(reaches: reaches))
        XCTAssertEqual(m.halfWeek.firstTotal, 6)
        XCTAssertEqual(m.halfWeek.secondTotal, 15)
    }

    func testReasonWordTrendUsesTheSameSplit() {
        let week = StudyTestData.week(reaches: [
            StudyTestData.reach(1, day: 0, "9:00", "one two three four five six seven eight nine ten"),
            StudyTestData.reach(2, day: 1, "9:00", "one two three four five six seven eight nine ten"),
            StudyTestData.reach(3, day: 2, "9:00", "one two three four five six seven eight nine ten"),
            // Day 3 is excluded from both halves — this 20-word monster
            // must not move either average.
            StudyTestData.reach(4, day: 3, "9:00", String(repeating: "word ", count: 20)),
            StudyTestData.reach(5, day: 4, "9:00", "one two three four"),
            StudyTestData.reach(6, day: 5, "9:00", "one two three four"),
            StudyTestData.reach(7, day: 6, "9:00", "one two three four"),
        ])
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.reasonWords.earlyAverage, 10)
        XCTAssertEqual(m.reasonWords.lateAverage, 4)
        XCTAssertEqual(m.reasonWords.earlyCount, 3)
        XCTAssertEqual(m.reasonWords.lateCount, 3)
        XCTAssertEqual(m.reasonWords.fall, 0.6, accuracy: 0.0001)
    }

    // MARK: Skips

    func testSkipCountsSeparateInterceptedFromSlidThrough() {
        let week = StudyTestData.week(reaches: [
            StudyTestData.reach(1, day: 0, "9:00", "logged"),
            StudyTestData.reach(2, day: 0, "10:00"),                       // skip
            StudyTestData.reach(3, day: 0, "11:00", intercepted: false),   // paused slide-through
        ])
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.skipTotal, 1, "0078's skip: intercepted, no reflection")
        XCTAssertEqual(m.unrecordedTotal, 2, "everything without words")
        XCTAssertEqual(m.skipRate, 2.0 / 3.0, accuracy: 0.0001)
    }

    // MARK: Piles

    func testInventedPileNameDissolvesIntoParent() {
        let reaches = [
            StudyTestData.reach(1, day: 0, "9:00", "checking on my sourdough thread again"),
            StudyTestData.reach(2, day: 1, "9:00", "the sourdough thread has news"),
        ]
        let good = WeekInstance.Pile(id: "good", parentClusterId: .check,
                                     name: "sourdough thread",
                                     reflectionIds: [StudyTestData.uuid(1), StudyTestData.uuid(2)])
        let bad = WeekInstance.Pile(id: "bad", parentClusterId: .check,
                                    name: "the bread watcher",   // invented, not verbatim
                                    reflectionIds: [StudyTestData.uuid(1), StudyTestData.uuid(2)])
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments([(1, .check), (2, .check)]),
            piles: [good, bad])
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.validPiles.map(\.id), ["good"])
        XCTAssertEqual(m.dissolvedPileIDs, ["bad"])
    }

    func testPileWithMisassignedMembersDissolves() {
        let reaches = [
            StudyTestData.reach(1, day: 0, "9:00", "taxes tab is still open"),
            StudyTestData.reach(2, day: 1, "9:00", "taxes tab, day four"),
        ]
        let pile = WeekInstance.Pile(id: "taxes", parentClusterId: .avoid,
                                     name: "taxes tab",
                                     reflectionIds: [StudyTestData.uuid(1), StudyTestData.uuid(2)])
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments([(1, .avoid), (2, .gap)]),  // one member elsewhere
            piles: [pile])
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.validPiles, [], "fewer than two members assigned to the parent")
        XCTAssertEqual(m.dissolvedPileIDs, ["taxes"])
    }

    // MARK: Sort aggregation

    func testSortAggregatesPilesAndBareTailToClusters() throws {
        let m = StudyMetrics(week: try StudyTestData.week("week_instagram_dense.json"))
        let sort = try XCTUnwrap(m.sort)
        XCTAssertEqual(sort.sortedTotal, 122)
        XCTAssertEqual(sort.tallies, [.more: 18, .same: 24, .less: 80])
        XCTAssertEqual(sort.clusterVerdicts, [
            .gap: .less, .avoid: .less, .blank: .less,
            .share: .more, .check: .same, .alone: .same,
        ])
        XCTAssertEqual(sort.lessClusters.map(\.id), [.gap, .avoid, .blank])
        XCTAssertEqual(sort.moreClusters.map(\.id), [.share])
        XCTAssertEqual(sort.sameClusters.map(\.id), [.alone, .check])
    }

    func testSortVerdictTieLeansTowardLess() {
        // Two reaches sorted less (pile), two sorted more (bare tail): a
        // dead tie resolves less > more > same — the user's ask for change.
        let reaches = [
            StudyTestData.reach(1, day: 0, "9:00", "taxes tab"),
            StudyTestData.reach(2, day: 1, "9:00", "taxes tab again"),
            StudyTestData.reach(3, day: 2, "9:00", "something else"),
            StudyTestData.reach(4, day: 3, "9:00", "another thing"),
        ]
        let pile = WeekInstance.Pile(id: "taxes", parentClusterId: .avoid,
                                     name: "taxes tab",
                                     reflectionIds: [StudyTestData.uuid(1), StudyTestData.uuid(2)])
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments([(1, .avoid), (2, .avoid), (3, .avoid), (4, .avoid)]),
            piles: [pile],
            sort: WeekInstance.Sort(outcomes: ["taxes": .less, "avoid": .more]))
        let m = StudyMetrics(week: week)
        XCTAssertEqual(m.sort?.clusterVerdicts[.avoid], .less)
    }

    func testDissolvedPileOutcomeIsIgnored() {
        let reaches = [
            StudyTestData.reach(1, day: 0, "9:00", "one thing"),
            StudyTestData.reach(2, day: 1, "9:00", "another thing"),
        ]
        let pile = WeekInstance.Pile(id: "ghost", parentClusterId: .gap,
                                     name: "never said this",
                                     reflectionIds: [StudyTestData.uuid(1), StudyTestData.uuid(2)])
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments([(1, .gap), (2, .gap)]),
            piles: [pile],
            sort: WeekInstance.Sort(outcomes: ["ghost": .less, "gap": .same]))
        let m = StudyMetrics(week: week)
        // The dissolved pile's outcome vanishes; its members fall back to
        // the bare-cluster tail, which the "gap" key covers in full.
        XCTAssertEqual(m.sort?.sortedTotal, 2)
        XCTAssertEqual(m.sort?.tallies, [.same: 2])
        XCTAssertEqual(m.sort?.clusterVerdicts[.gap], .same)
    }

    // MARK: The dense fixture, number for number

    func testDenseFixtureMetrics() throws {
        let m = StudyMetrics(week: try StudyTestData.week("week_instagram_dense.json"))
        XCTAssertEqual(m.reachesTotal, 191)
        XCTAssertEqual(m.loggedTotal, 148)
        XCTAssertEqual(m.skipTotal, 40)
        XCTAssertEqual(m.unrecordedTotal, 43)
        XCTAssertEqual(m.byDay, [31, 9, 30, 32, 29, 31, 29])
        XCTAssertEqual(m.byHour[22], 27)
        XCTAssertEqual(m.bandCounts, [.late: 51, .morning: 37, .work: 48, .evening: 55])
        XCTAssertEqual(m.dayZScores[1], -2.427, accuracy: 0.001, "the hiking Tuesday")
        XCTAssertEqual(m.topCluster, StudyMetrics.TopCluster(id: .gap, count: 41))
        XCTAssertEqual(m.threadCount, 6)
        XCTAssertEqual(m.peakHour, 22)
        XCTAssertEqual(m.peakBand?.band, .evening)
        XCTAssertEqual(m.peakBand?.count, 55)
        // The strongest hour link is the design's whole point: every one of
        // the 34 "alone" entries landed in the late band.
        XCTAssertEqual(m.hourLinks.first,
                       StudyMetrics.HourLink(cluster: .alone, band: .late,
                                             linkCount: 34, clusterTotal: 34, share: 1.0))
        XCTAssertEqual(m.validPiles.count, 3)
        XCTAssertEqual(m.dissolvedPileIDs, [])
    }

    func testSparseFixtureMetrics() throws {
        let m = StudyMetrics(week: try StudyTestData.week("week_claude_sparse.json"))
        XCTAssertEqual(m.reachesTotal, 26)
        XCTAssertEqual(m.loggedTotal, 18)
        XCTAssertEqual(m.unrecordedTotal, 8)
        XCTAssertEqual(m.byDay, [5, 3, 4, 4, 4, 3, 3])
        XCTAssertEqual(m.topCluster, StudyMetrics.TopCluster(id: .unblock, count: 7))
        XCTAssertEqual(m.threadCount, 6)
        XCTAssertNil(m.sort)
        XCTAssertEqual(m.hourLinks, [], "unblock links at 5 of 7 — below the 80% bar")
    }

    // MARK: Formatting

    func testFormattingTables() {
        XCTAssertEqual(StudyFormat.hourLabel(0), "12 AM")
        XCTAssertEqual(StudyFormat.hourLabel(2), "2 AM")
        XCTAssertEqual(StudyFormat.hourLabel(12), "12 PM")
        XCTAssertEqual(StudyFormat.hourLabel(22), "10 PM")
        XCTAssertEqual(HourBand.late.startLabel, "10 PM")
        XCTAssertEqual(HourBand.late.endLabel, "2 AM")
        XCTAssertEqual(StudyFormat.ratio(1.44), "1.4")
        XCTAssertEqual(StudyFormat.ratio(3.0), "3")
        XCTAssertEqual(StudyFormat.dateRange(startsOn: "2026-08-17", endsOn: "2026-08-23"),
                       "Aug 17-23")
        XCTAssertEqual(StudyFormat.dateRange(startsOn: "2026-08-28", endsOn: "2026-09-03"),
                       "Aug 28-Sep 3")
    }
}
