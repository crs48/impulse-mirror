import XCTest
@testable import ImpulseMirror

/// The Swift half of the WP0 contract gate (0083): the fixtures under
/// `Packs/Fixtures/` decode through `WeekInstance`, the `ClusterID` mirror
/// matches `Packs/taxonomy.json`, unknown ids are a decoding failure (the
/// enum-only rule), and the report skeleton is the 15 canonical keys with
/// `turnbacks` cut (gate D2).
///
/// Fixtures load repo-relative via `#filePath` (the `DocumentGoldenTests`
/// pattern) — no test-resource plumbing, works identically on the dev Mac,
/// the self-hosted runner, and `clean-build.yml`'s cold checkout.
final class StudyContractsTests: XCTestCase {

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)      // ImpulseMirrorTests/StudyContractsTests.swift
            .deletingLastPathComponent()      // ImpulseMirrorTests/
            .deletingLastPathComponent()      // repo root
            .appendingPathComponent("Packs/Fixtures/\(name)")
    }

    private func loadWeek(_ name: String) throws -> WeekInstance {
        let data = try Data(contentsOf: fixtureURL(name))
        return try WeekInstance.decoder().decode(WeekInstance.self, from: data)
    }

    // MARK: Fixtures round-trip

    func testDenseFixtureDecodesWithTheNarrativeNumbers() throws {
        let week = try loadWeek("week_instagram_dense.json")
        XCTAssertEqual(week.study.family, .socialFeed)
        XCTAssertEqual(week.reaches.count, 191)
        XCTAssertEqual(week.loggedReaches.count, 148)
        XCTAssertEqual(week.clusters?.assignments.count, 148)

        // The hiking Tuesday: 9 reaches on 2026-08-18.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let tuesday = week.reaches.filter {
            utc.dateComponents([.day], from: $0.at).day == 18
        }
        XCTAssertEqual(tuesday.count, 9)

        // Sort + closing present; share-card title is a top-quote pick (D3).
        XCTAssertNotNil(week.sort)
        let top = try XCTUnwrap(week.quotes?.top)
        let pick = try XCTUnwrap(week.closing?.shareCardQuoteId)
        XCTAssertTrue(top.contains(pick))
    }

    func testSparseFixtureDecodesBelowTheRhythmFloor() throws {
        let week = try loadWeek("week_claude_sparse.json")
        XCTAssertEqual(week.study.family, .llm)
        XCTAssertEqual(week.reaches.count, 26)
        XCTAssertLessThan(week.reaches.count, 40)   // rhythm hides
        XCTAssertEqual(week.loggedReaches.count, 18)
        XCTAssertNil(week.sort)                     // no sort, no doors
        XCTAssertNil(week.closing?.anomalyAnswers)  // anomalies hide
        XCTAssertNotNil(week.baseline)              // answers_echo renders
        XCTAssertNotNil(week.closing?.intention)    // intention renders
    }

    func testRoundTripPreservesTheWeek() throws {
        let week = try loadWeek("week_instagram_dense.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(week)
        let again = try WeekInstance.decoder().decode(WeekInstance.self, from: data)
        XCTAssertEqual(week, again)
    }

    // MARK: The enum-only rule

    func testUnknownClusterIdRejectsTheBatch() throws {
        var json = try String(contentsOf: fixtureURL("week_instagram_dense.json"), encoding: .utf8)
        // Corrupt exactly one assignment value.
        json = json.replacingOccurrences(of: "\"gap\"", with: "\"brand_new_id\"")
        XCTAssertThrowsError(
            try WeekInstance.decoder().decode(WeekInstance.self, from: Data(json.utf8))
        )
    }

    func testClassifyAnswerRejectsUnknownIds() {
        let hostile = """
        {"assignments":[{"reflection_id":"00000000-0000-4000-8A00-000000000001","cluster_id":"midnight_correspondent"}]}
        """
        XCTAssertThrowsError(
            try JSONDecoder().decode(StudyDeskAnswer.Classify.self, from: Data(hostile.utf8))
        )
    }

    // MARK: Taxonomy sync (the single source of truth)

    func testClusterIDMirrorsTaxonomyJSON() throws {
        struct Entry: Decodable { let id: String }
        struct Family: Decodable { let extra: [Entry] }
        struct Taxonomy: Decodable {
            let core: [Entry]
            let families: [String: Family]
            let reserved: [Entry]
        }
        let url = fixtureURL("").deletingLastPathComponent() // Packs/Fixtures/ -> Packs/
            .deletingLastPathComponent()
            .appendingPathComponent("Packs/taxonomy.json")
        let tax = try JSONDecoder().decode(Taxonomy.self, from: Data(contentsOf: url))
        let fileIds = Set(
            tax.core.map(\.id)
                + tax.families.values.flatMap { $0.extra.map(\.id) }
                + tax.reserved.map(\.id)
        )
        XCTAssertEqual(Set(ClusterID.allCases.map(\.rawValue)), fileIds)
    }

    // MARK: Skeleton

    func testSkeletonIsFifteenKeysWithTurnbacksCut() {
        XCTAssertEqual(SectionKey.canonicalOrder.count, 15)
        XCTAssertFalse(SectionKey.canonicalOrder.map(\.rawValue).contains("turnbacks"))
        XCTAssertEqual(SectionKey.canonicalOrder.first, .header)
        XCTAssertEqual(SectionKey.canonicalOrder.last, .archive)
        // Detectors: six, no turnback_cluster (gate D2).
        XCTAssertEqual(WeekInstance.DetectorID.allCases.count, 6)
    }
}
