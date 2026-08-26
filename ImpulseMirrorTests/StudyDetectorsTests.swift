import XCTest
@testable import ImpulseMirror

/// The six detectors (gate D2: six, no turnback anything): each fires on a
/// crafted week and stays silent on the flat week; curiosity_rank orders by
/// strength; the fixture weeks reproduce the closing questions their
/// narratives answered.
final class StudyDetectorsTests: XCTestCase {

    private func findings(_ week: WeekInstance) -> [DetectorFinding] {
        StudyDetectors.findings(from: StudyMetrics(week: week))
    }

    // MARK: The flat week

    func testNothingFiresOnAFlatWeek() {
        XCTAssertEqual(findings(StudyTestData.flatWeek()), [])
    }

    // MARK: spike_day

    func testSpikeDayFires() {
        var reaches: [WeekInstance.Reach] = []
        var n = 0
        for day in 0..<7 {
            let count = day == 0 ? 20 : 2
            for i in 0..<count {
                n += 1
                reaches.append(StudyTestData.reach(n, day: day, i % 2 == 0 ? "9:30" : "14:30"))
            }
        }
        let fired = findings(StudyTestData.week(reaches: reaches))
        XCTAssertEqual(fired.map(\.id), [.spikeDay])
        let f = fired[0]
        XCTAssertEqual(f.observation.templateID, "anomalies.observed.spike_day")
        XCTAssertEqual(f.observation.slots,
                       ["weekday": "Monday", "count": "20", "avg": "2"])
        XCTAssertEqual(f.question.templateID, "question.spike_day")
        XCTAssertEqual(f.question.slots, ["weekday": "Monday", "ratio": "10"])
    }

    // MARK: quiet_day

    func testQuietDayFires() {
        var reaches: [WeekInstance.Reach] = []
        var n = 0
        for day in 0..<7 {
            let count = day == 2 ? 2 : 20
            for i in 0..<count {
                n += 1
                reaches.append(StudyTestData.reach(n, day: day, i % 2 == 0 ? "9:30" : "14:30"))
            }
        }
        let fired = findings(StudyTestData.week(reaches: reaches))
        XCTAssertEqual(fired.map(\.id), [.quietDay])
        let f = fired[0]
        XCTAssertEqual(f.observation.templateID, "anomalies.observed.quiet_day")
        XCTAssertEqual(f.observation.slots,
                       ["weekday": "Wednesday", "count": "2", "avg": "20"])
        XCTAssertEqual(f.question.templateID, "question.quiet_day")
        XCTAssertEqual(f.question.slots, f.observation.slots)
    }

    // MARK: late_night

    func testLateNightFires() {
        // 4 of 10 reaches after 10 PM; day counts stay inside |z| < 1.5.
        let times: [(Int, String)] = [
            (0, "23:10"), (0, "13:00"), (1, "23:40"), (2, "12:00"),
            (3, "23:05"), (3, "14:00"), (4, "0:30"), (5, "9:00"),
            (5, "13:30"), (6, "15:00"),
        ]
        var reaches: [WeekInstance.Reach] = []
        for (n, dt) in times.enumerated() {
            reaches.append(StudyTestData.reach(n + 1, day: dt.0, dt.1))
        }
        let fired = findings(StudyTestData.week(reaches: reaches))
        XCTAssertEqual(fired.map(\.id), [.lateNight])
        XCTAssertEqual(fired[0].observation.slots,
                       ["band_pct": "40", "late_start": "10 PM"])
    }

    // MARK: cluster_dominates

    func testClusterDominatesFires() {
        // 5 of 10 logged under gap (spread over three bands so no hour link).
        let spec: [(Int, Int, String, ClusterID)] = [
            (1, 0, "9:00", .gap), (2, 1, "13:00", .gap), (3, 2, "18:00", .gap),
            (4, 3, "9:00", .gap), (5, 4, "13:00", .gap),
            (6, 5, "18:00", .avoid), (7, 6, "9:00", .avoid), (8, 0, "13:00", .avoid),
            (9, 1, "18:00", .share), (10, 2, "9:00", .share),
        ]
        let reaches = spec.map {
            StudyTestData.reach($0.0, day: $0.1, $0.2, "same words each time")
        }
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments(spec.map { ($0.0, $0.3) }))
        let fired = findings(week)
        XCTAssertEqual(fired.map(\.id), [.clusterDominates])
        XCTAssertEqual(fired[0].observation.slots,
                       ["cluster_label": "Filling a gap / a wait",
                        "cluster_count": "5", "logged_total": "10"])
        XCTAssertEqual(fired[0].question.slots,
                       ["cluster_label": "Filling a gap / a wait"])
    }

    // MARK: reasons_collapsing

    func testReasonsCollapsingFires() {
        let week = StudyTestData.week(reaches: [
            StudyTestData.reach(1, day: 0, "9:00",
                                "one two three four five six seven eight nine ten"),
            StudyTestData.reach(2, day: 1, "13:00",
                                "one two three four five six seven eight nine ten"),
            StudyTestData.reach(3, day: 2, "18:00",
                                "one two three four five six seven eight nine ten"),
            StudyTestData.reach(4, day: 3, "12:00"),   // keeps the day counts flat
            StudyTestData.reach(5, day: 4, "9:00", "three words now"),
            StudyTestData.reach(6, day: 5, "13:00", "three words now"),
            StudyTestData.reach(7, day: 6, "18:00", "three words now"),
        ])
        let fired = findings(week)
        XCTAssertEqual(fired.map(\.id), [.reasonsCollapsing])
        XCTAssertEqual(fired[0].observation.slots,
                       ["early_words": "10", "late_words": "3"])
        XCTAssertEqual(fired[0].question.templateID, "question.reasons_collapsing")
        XCTAssertEqual(fired[0].question.slots, [:])
    }

    func testReasonsCollapsingNeedsTheSampleFloor() {
        // A 10-word reason and a 2-word reason is a coincidence, not a
        // trend: below three logged per half, nothing fires. One reach per
        // day keeps every other detector quiet.
        var reaches = [
            StudyTestData.reach(1, day: 0, "9:00",
                                "one two three four five six seven eight nine ten"),
            StudyTestData.reach(7, day: 6, "13:00", "two words"),
        ]
        for day in 1...5 {
            reaches.append(StudyTestData.reach(day + 1, day: day, "12:00"))
        }
        XCTAssertEqual(findings(StudyTestData.week(reaches: reaches)), [])
    }

    // MARK: cluster_hour_link

    func testClusterHourLinkFires() {
        let spec: [(Int, Int, String, ClusterID)] = [
            // Four "alone" entries, all late — the link.
            (1, 0, "23:00", .alone), (2, 1, "23:00", .alone),
            (3, 2, "23:00", .alone), (4, 3, "23:00", .alone),
            // Ballast spread over bands and days so nothing else fires.
            (5, 0, "9:00", .gap), (6, 1, "13:00", .gap), (7, 2, "9:00", .gap),
            (8, 3, "13:00", .gap), (9, 4, "18:00", .gap),
            (10, 4, "9:00", .share), (11, 5, "13:00", .share),
            (12, 5, "18:00", .share), (13, 6, "9:00", .share),
            (14, 6, "13:00", .check),
        ]
        let reaches = spec.map {
            StudyTestData.reach($0.0, day: $0.1, $0.2, "same words each time")
        }
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments(spec.map { ($0.0, $0.3) }))
        let fired = findings(week)
        XCTAssertEqual(fired.map(\.id), [.clusterHourLink])
        XCTAssertEqual(fired[0].observation.slots,
                       ["link_count": "4", "cluster_total": "4",
                        "cluster_label": "Feeling alone", "band_phrase": "late at night"])
        XCTAssertEqual(fired[0].question.slots,
                       ["cluster_label": "Feeling alone", "band_phrase": "late at night"])
    }

    func testClusterHourLinkNeedsTheClusterFloor() {
        // Two entries in one band is not a pattern (floor: three).
        let spec: [(Int, Int, String, ClusterID)] = [
            (1, 0, "23:00", .alone), (2, 1, "23:00", .alone),
            (3, 0, "9:00", .gap), (4, 1, "13:00", .gap), (5, 2, "18:00", .gap),
            (6, 3, "9:00", .share), (7, 4, "13:00", .share), (8, 5, "18:00", .share),
            (9, 6, "9:00", .check), (10, 2, "13:00", .check), (11, 3, "18:00", .check),
        ]
        let reaches = spec.map {
            StudyTestData.reach($0.0, day: $0.1, $0.2, "same words each time")
        }
        let week = StudyTestData.week(
            reaches: reaches,
            clusters: StudyTestData.assignments(spec.map { ($0.0, $0.3) }))
        XCTAssertEqual(findings(week), [])
    }

    // MARK: curiosity_rank and the caps

    func testDenseFixtureRanksQuietDayOverHourLink() throws {
        let fired = findings(try StudyTestData.week("week_instagram_dense.json"))
        // quiet_day: |z| 2.427 / 1.5 = 1.62; hour link: 1.0 / 0.8 = 1.25.
        XCTAssertEqual(fired.map(\.id), [.quietDay, .clusterHourLink])
        XCTAssertGreaterThan(fired[0].strength, fired[1].strength)
        // The top-2 closing questions are exactly the two the fixture's
        // closing answered — the narrative and the predicates agree.
        let questions = StudyDetectors.closingQuestions(fired).map(\.id)
        XCTAssertEqual(questions, [.quietDay, .clusterHourLink])
        let answered = try StudyTestData.week("week_instagram_dense.json")
            .closing?.anomalyAnswers?.map(\.detectorId)
        XCTAssertEqual(questions, answered)
    }

    func testSparseFixtureFiresSpikeDayOnly() throws {
        let fired = findings(try StudyTestData.week("week_claude_sparse.json"))
        XCTAssertEqual(fired.map(\.id), [.spikeDay])
        XCTAssertEqual(fired[0].observation.slots["weekday"], "Monday")
    }

    func testCapsAreTwoQuestionsFourObservations() {
        let filler = (0..<6).map { i in
            DetectorFinding(id: WeekInstance.DetectorID.allCases[i],
                            strength: Double(6 - i),
                            observation: SlotFill(templateID: "t\(i)", slots: [:]),
                            question: SlotFill(templateID: "q\(i)", slots: [:]))
        }
        XCTAssertEqual(StudyDetectors.closingQuestions(filler).count, 2)
        XCTAssertEqual(StudyDetectors.observations(filler).count, 4)
    }
}
