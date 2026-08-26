import XCTest
@testable import ImpulseMirror

/// The pure sort engine (0083 WP6): unit construction from a week, the
/// top-10 pile cap with the tail pre-grouped under parent clusters (0081's
/// amendment), the outcome fan-out that keeps `StudyMetrics`' coverage
/// arithmetic exact, and determinism — a paused sort must resume into the
/// same sequence.
final class SortEngineTests: XCTestCase {

    // MARK: - Units from the dense fixture

    func testDenseFixtureBuildsNinePilesLargestFirst() throws {
        let week = try StudyTestData.week("week_instagram_dense.json")
        let units = SortEngine.units(from: week)

        XCTAssertEqual(units.map(\.id),
                       ["gap", "alone", "avoid", "check", "share", "blank",
                        "feeling-alone-late", "sourdough-thread", "taxes-tab"],
                       "count-descending, ties piles-first then canonical")
        XCTAssertEqual(units.map(\.count), [41, 26, 23, 16, 12, 11, 8, 6, 5])
        // Every logged, classified reflection is sortable exactly once.
        XCTAssertEqual(units.map(\.count).reduce(0, +), 148)
        // Tail units carry the frozen labels; pile units their verbatim names.
        XCTAssertEqual(units.first?.name, "Filling a gap / a wait")
        XCTAssertEqual(units.last?.name, "taxes tab")
        // Entries are oldest-first and verbatim.
        for unit in units {
            let dates = unit.entries.map(\.at)
            XCTAssertEqual(dates, dates.sorted(), "\(unit.id) entries oldest first")
        }
    }

    func testWeekWithoutClustersHasNoUnits() {
        let week = StudyTestData.week(reaches: [StudyTestData.reach(1, day: 0, "9:00", "hi")])
        XCTAssertTrue(SortEngine.units(from: week).isEmpty)
    }

    // MARK: - The pile cap and the pre-grouped tail

    /// Twelve piles in one cluster: pile i has 14-i members whose text opens
    /// with its verbatim marker name. Three unpiled `gap` reflections and
    /// four `avoid` reflections ride as tails.
    private func cappedWeek() -> WeekInstance {
        var reaches: [WeekInstance.Reach] = []
        var pairs: [(Int, ClusterID)] = []
        var piles: [WeekInstance.Pile] = []
        var n = 0
        for pile in 1...12 {
            var ids: [UUID] = []
            for _ in 0..<(14 - pile) {
                n += 1
                let day = n % 7
                reaches.append(StudyTestData.reach(n, day: day, "10:0\(n % 6)",
                                                   "marker\(pile) pulled me in again"))
                pairs.append((n, .gap))
                ids.append(StudyTestData.uuid(n))
            }
            piles.append(WeekInstance.Pile(id: String(format: "pile-%02d", pile),
                                           parentClusterId: .gap,
                                           name: "marker\(pile)",
                                           reflectionIds: ids))
        }
        for _ in 0..<3 {
            n += 1
            reaches.append(StudyTestData.reach(n, day: n % 7, "12:00", "just drifting"))
            pairs.append((n, .gap))
        }
        for _ in 0..<4 {
            n += 1
            reaches.append(StudyTestData.reach(n, day: n % 7, "15:00", "dodging the email"))
            pairs.append((n, .avoid))
        }
        return StudyTestData.week(reaches: reaches,
                                  clusters: StudyTestData.assignments(pairs),
                                  piles: piles)
    }

    func testPileCapKeepsTopTenAndPreGroupsTheTail() {
        let units = SortEngine.units(from: cappedWeek())

        let pileUnits = units.filter {
            if case .pile = $0.kind { return true } else { return false }
        }
        XCTAssertEqual(pileUnits.count, SortEngine.pileCap)
        XCTAssertEqual(pileUnits.map(\.id),
                       (1...10).map { String(format: "pile-%02d", $0) },
                       "the ten largest piles sort individually")

        let gapTail = units.first { $0.id == ClusterID.gap.rawValue }
        guard case .clusterTail(.gap, let tailPileIDs) = gapTail?.kind else {
            return XCTFail("gap tail unit missing")
        }
        XCTAssertEqual(tailPileIDs, ["pile-11", "pile-12"],
                       "squeezed-out piles ride their parent cluster")
        XCTAssertEqual(gapTail?.count, 3 + 3 + 2,
                       "unpiled remainder plus both squeezed piles' members")
        XCTAssertEqual(gapTail?.name, ClusterID.gap.label)

        let avoidTail = units.first { $0.id == ClusterID.avoid.rawValue }
        guard case .clusterTail(.avoid, let avoidPiles) = avoidTail?.kind else {
            return XCTFail("avoid tail unit missing")
        }
        XCTAssertTrue(avoidPiles.isEmpty)
        XCTAssertEqual(avoidTail?.count, 4)

        XCTAssertEqual(units.count, 12, "ten piles + two cluster tails")
    }

    func testUnitsAreDeterministic() {
        let week = cappedWeek()
        XCTAssertEqual(SortEngine.units(from: week), SortEngine.units(from: week))
    }

    // MARK: - Outcome accumulation and the fan-out

    func testTailVerdictFansOutToSqueezedPiles() {
        let week = cappedWeek()
        let units = SortEngine.units(from: week)
        var steps: [SortStep] = []
        for unit in units {
            let verdict: WeekInstance.SortVerdict =
                unit.id == ClusterID.gap.rawValue ? .less : .same
            steps.append(SortStep(unitID: unit.id, verdict: verdict))
        }
        let outcomes = SortEngine.outcomes(units: units, steps: steps)

        XCTAssertEqual(outcomes["gap"], .less)
        XCTAssertEqual(outcomes["pile-11"], .less,
                       "the tail's verdict covers its squeezed piles")
        XCTAssertEqual(outcomes["pile-12"], .less)
        XCTAssertEqual(outcomes["pile-01"], .same)
        XCTAssertEqual(outcomes.count, 12 + 2)
    }

    /// The whole point of the fan-out: feed the accumulated outcomes back
    /// through the frozen contract shape and `StudyMetrics`' coverage
    /// arithmetic counts every classified reflection exactly once.
    func testOutcomesRoundTripThroughStudyMetricsCoverage() throws {
        var week = cappedWeek()
        let units = SortEngine.units(from: week)
        let steps = units.map { SortStep(unitID: $0.id, verdict: .less) }
        week.sort = WeekInstance.Sort(outcomes: SortEngine.outcomes(units: units,
                                                                    steps: steps))
        let metrics = StudyMetrics(week: week)
        let resolution = try XCTUnwrap(metrics.sort)
        XCTAssertEqual(resolution.sortedTotal, units.map(\.count).reduce(0, +),
                       "pile keys + bare keys cover every reflection once")
        XCTAssertEqual(resolution.tallies[.less], resolution.sortedTotal)
    }

    func testDenseFixtureFullSortCoversAll148() throws {
        var week = try StudyTestData.week("week_instagram_dense.json")
        let units = SortEngine.units(from: week)
        let steps = units.map { SortStep(unitID: $0.id, verdict: .same) }
        week.sort = WeekInstance.Sort(outcomes: SortEngine.outcomes(units: units,
                                                                    steps: steps))
        XCTAssertEqual(StudyMetrics(week: week).sort?.sortedTotal, 148)
    }

    func testOutcomesIgnoreUnknownUnits() {
        let units = SortEngine.units(from: cappedWeek())
        let outcomes = SortEngine.outcomes(
            units: units,
            steps: [SortStep(unitID: "no-such-unit", verdict: .more)])
        XCTAssertTrue(outcomes.isEmpty)
    }
}
