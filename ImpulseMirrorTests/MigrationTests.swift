import XCTest
import SwiftData
@testable import ImpulseMirror

/// The v2 fresh lineage, proven (0080 finding 1, 0083 WP2). The old suite
/// here proved the v1 migration chain (V1 → V4); that chain is dead — no
/// store opens through it, and this file's name survives while its subject
/// changes, per the WP2 brief. Three proofs now:
///
/// - **The legacy era is deleted, wholesale.** A genuine old-lineage store on
///   disk (fabricated from the frozen `SchemaV2` classes), its sidecars, its
///   quarantine set, and the card-era review JSONs are all removed by
///   `LegacyCleanup.purgeLegacyLineage` — and the app lands cleanly: the new
///   lineage opens empty beside the rubble. The purge is keyed on the legacy
///   file's existence (no UserDefaults latch), so a device that already
///   purged, and a fresh install, are both no-ops — which is also what keeps
///   the still-alive old review flow's *post*-upgrade JSONs safe.
/// - **`StudySchemaV1` obeys the 0065 sync-readiness rules**, structurally
///   asserted so they are enforced rather than remembered: no uniqueness
///   anywhere, every attribute optional or defaulted, every relationship
///   inverse-paired and non-`.deny`, prose cloud-encrypted.
/// - **The new lineage round-trips on disk** through `StudyMigrationPlan`:
///   a study, its surveys, and a classified reach survive a real close and
///   reopen.
@MainActor
final class MigrationTests: XCTestCase {

    // MARK: - Scratch directories

    /// Sweep the directories the *previous* run left behind, before this run
    /// opens anything. Deliberately not a teardown block: a `ModelContainer`
    /// has no close, and deleting a directory while SQLite still holds the
    /// files prints `BUG IN CLIENT OF libsqlite3.dylib` noise — the previous
    /// suite documented this at length; the rule carries over.
    override class func setUp() {
        super.setUp()
        let fm = FileManager.default
        let leftovers = (try? fm.contentsOfDirectory(at: fm.temporaryDirectory,
                                                     includingPropertiesForKeys: nil)) ?? []
        for dir in leftovers where dir.lastPathComponent.hasPrefix("migration-") {
            try? fm.removeItem(at: dir)
        }
    }

    private func makeScratchDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Open a v2 store at `url` through the plan — what `AppDatabase` does.
    private func openStudyLineage(at url: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        return try ModelContainer(
            for: schema,
            migrationPlan: StudyMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, url: url)])
    }

    /// Fabricate a genuine v1-era store at `url`, written by the frozen
    /// `SchemaV2` classes — the shape a real 0054-era device carries. Which
    /// legacy version does not matter to the purge (it deletes files, not
    /// schemas); V2 is used because its classes are true frozen copies.
    private func writeLegacyStore(at url: URL) throws {
        try autoreleasepool {
            let v2Schema = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(
                for: v2Schema,
                configurations: [ModelConfiguration(schema: v2Schema, url: url)])
            let ctx = ModelContext(container)
            let app = SchemaV2.Target(displayName: "Instagram", urlScheme: "instagram://")
            ctx.insert(app)
            // Insert first, wire after — the frozen-schema seeding rule the
            // old suite measured (relationships passed to a frozen model's
            // `init` resolve their entity by name, ambiguously).
            let reach = SchemaV2.Reach(at: Date(), surface: "appIntent", intercepted: true,
                                       reflection: "bored on the couch", inputMethod: "typed")
            ctx.insert(reach)
            reach.target = app
            try ctx.save()
        }
    }

    // MARK: - The legacy purge

    func testPurgeDeletesTheLegacyStoreItsSidecarsAndTheReviewJSONs() throws {
        let dir = try makeScratchDirectory()
        let legacyURL = dir.appendingPathComponent("default.store")
        try writeLegacyStore(at: legacyURL)

        let fm = FileManager.default
        // A quarantine set from a hypothetical earlier failed open (0054's
        // `*.broken` naming) — the purge must take these too.
        fm.createFile(atPath: dir.appendingPathComponent("default.store.broken").path,
                      contents: Data("junk".utf8))

        // Card-era review JSONs, plus a non-JSON bystander that is not ours.
        let reviews = dir.appendingPathComponent("WeeklyReviews", isDirectory: true)
        try fm.createDirectory(at: reviews, withIntermediateDirectories: true)
        fm.createFile(atPath: reviews.appendingPathComponent("2026-07-19.json").path,
                      contents: Data("{}".utf8))
        fm.createFile(atPath: reviews.appendingPathComponent("2026-07-26.json").path,
                      contents: Data("{}".utf8))
        fm.createFile(atPath: reviews.appendingPathComponent("README.txt").path,
                      contents: Data("keep".utf8))

        XCTAssertTrue(fm.fileExists(atPath: legacyURL.path), "fixture: the legacy store exists")

        LegacyCleanup.purgeLegacyLineage(legacyStoreURL: legacyURL, reviewsDirectory: reviews)

        let remaining = (try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))
            .map(\.lastPathComponent)
        XCTAssertFalse(remaining.contains { $0.hasPrefix("default.store") },
                       "the store, its -wal/-shm sidecars, and the .broken set all go: \(remaining)")
        let reviewsLeft = (try fm.contentsOfDirectory(at: reviews, includingPropertiesForKeys: nil))
            .map(\.lastPathComponent)
        XCTAssertEqual(reviewsLeft, ["README.txt"],
                       "every card-era JSON goes; non-JSON files are not ours to sweep")
    }

    /// The app lands cleanly on the rubble: after the purge, the new lineage
    /// opens EMPTY at its own URL — no crash, no resurrection of old rows.
    func testAfterThePurgeTheNewLineageOpensClean() throws {
        let dir = try makeScratchDirectory()
        let legacyURL = dir.appendingPathComponent("default.store")
        try writeLegacyStore(at: legacyURL)
        let reviews = dir.appendingPathComponent("WeeklyReviews", isDirectory: true)
        try FileManager.default.createDirectory(at: reviews, withIntermediateDirectories: true)

        LegacyCleanup.purgeLegacyLineage(legacyStoreURL: legacyURL, reviewsDirectory: reviews)

        let container = try openStudyLineage(at: dir.appendingPathComponent("Study.store"))
        let ctx = ModelContext(container)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Target>()), 0,
                       "a fresh start is a fresh start — nothing migrates (0080: no users)")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Study>()), 0)
    }

    /// The one-shot keying, without a latch: no legacy store means no sweep,
    /// so review JSONs written AFTER the upgrade (the old flow stays alive
    /// until WP7's swap PR) are never collateral damage — and running the
    /// purge twice is harmless.
    func testPurgeWithoutALegacyStoreLeavesReviewJSONsAlone() throws {
        let dir = try makeScratchDirectory()
        let absentLegacyURL = dir.appendingPathComponent("default.store")   // never created
        let reviews = dir.appendingPathComponent("WeeklyReviews", isDirectory: true)
        try FileManager.default.createDirectory(at: reviews, withIntermediateDirectories: true)
        let postUpgrade = reviews.appendingPathComponent("2026-08-30.json")
        FileManager.default.createFile(atPath: postUpgrade.path, contents: Data("{}".utf8))

        LegacyCleanup.purgeLegacyLineage(legacyStoreURL: absentLegacyURL, reviewsDirectory: reviews)

        XCTAssertTrue(FileManager.default.fileExists(atPath: postUpgrade.path),
                      "a review generated after the purge already ran must survive later launches")
    }

    func testPurgeIsIdempotent() throws {
        let dir = try makeScratchDirectory()
        let legacyURL = dir.appendingPathComponent("default.store")
        try writeLegacyStore(at: legacyURL)
        let reviews = dir.appendingPathComponent("WeeklyReviews", isDirectory: true)
        try FileManager.default.createDirectory(at: reviews, withIntermediateDirectories: true)

        LegacyCleanup.purgeLegacyLineage(legacyStoreURL: legacyURL, reviewsDirectory: reviews)
        LegacyCleanup.purgeLegacyLineage(legacyStoreURL: legacyURL, reviewsDirectory: reviews)

        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyURL.path))
    }

    // MARK: - The new lineage stays CloudKit-legal (0065)

    /// CloudKit's admission requirements, asserted rather than remembered.
    /// The fresh-lineage reset bought freedom from the past, not the future
    /// (0080 finding 1): these rules bind `StudySchemaV1` from day one, and
    /// failing here makes the cost visible in the PR that causes it.
    func testStudyLineageMeetsCloudKitRequirements() throws {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        XCTAssertEqual(Set(schema.entities.map(\.name)),
                       ["Target", "Reach", "WebTarget", "TrackingPeriod",
                        "Study", "EntrySurvey", "ClosingSurvey"],
                       "the v2 model set — WebTarget stays (parked, not dead, 0066)")

        for entity in schema.entities {
            XCTAssertTrue(entity.uniquenessConstraints.isEmpty,
                          """
                          \(entity.name) declares a uniqueness constraint. CloudKit \
                          cannot enforce uniqueness across devices and refuses the \
                          schema outright — enforce by hand in app code instead \
                          (single-active studies live in StudyStore for exactly \
                          this reason).
                          """)

            for attribute in entity.attributes {
                XCTAssertFalse(attribute.isUnique,
                               "\(entity.name).\(attribute.name) is unique; CloudKit forbids it")
                XCTAssertTrue(attribute.isOptional || attribute.defaultValue != nil,
                              """
                              \(entity.name).\(attribute.name) is neither optional nor \
                              defaulted. CloudKit requires one or the other — give it a \
                              schema default (init can still set it explicitly).
                              """)
            }

            for relationship in entity.relationships {
                XCTAssertNotNil(relationship.inverseName,
                                """
                                \(entity.name).\(relationship.name) has no inverse. \
                                CloudKit requires every relationship to have one.
                                """)
                XCTAssertNotEqual(relationship.deleteRule, .deny,
                                  "\(entity.name).\(relationship.name) uses .deny, which CloudKit forbids")
            }
        }
    }

    /// The user's words can never be readable in iCloud, and encryption
    /// cannot be added to a field after its schema reaches CloudKit
    /// production (0065). The v2 lineage has more prose than the old one —
    /// every survey field that can carry the user's words is pinned here.
    func testProseFieldsAreMarkedForCloudEncryption() throws {
        let schema = Schema(versionedSchema: StudySchemaV1.self)

        func assertEncrypted(_ entityName: String, _ attributeNames: [String],
                             file: StaticString = #filePath, line: UInt = #line) throws {
            let entity = try XCTUnwrap(schema.entities.first { $0.name == entityName },
                                       "\(entityName) missing from the schema", file: file, line: line)
            for name in attributeNames {
                let attribute = try XCTUnwrap(entity.attributes.first { $0.name == name },
                                              "\(entityName).\(name) missing", file: file, line: line)
                XCTAssertTrue(attribute.options.contains(.allowsCloudEncryption),
                              "\(entityName).\(name) must stay cloud-encrypted (0065)",
                              file: file, line: line)
            }
        }

        try assertEncrypted("Reach", ["reflection"])
        try assertEncrypted("EntrySurvey", ["answer1", "answer2", "answer3"])
        try assertEncrypted("ClosingSurvey", ["sortOutcomesJSON", "anomalyAnswersJSON", "intention"])
    }

    // MARK: - The new lineage round-trips on disk

    /// A real close-and-reopen through the plan: the whole study aggregate —
    /// row, surveys, a classified reach — survives, and the JSON-backed
    /// survey payloads decode back through the frozen contract types.
    func testStudyAggregateSurvivesACloseAndReopen() throws {
        let dir = try makeScratchDirectory()
        let url = dir.appendingPathComponent("Study.store")
        let startsAt = Date(timeIntervalSince1970: 1_755_400_000)
        let endsAt = startsAt.addingTimeInterval(7 * 86_400)
        var studyId: UUID!
        var reachId: UUID!

        try autoreleasepool {
            let container = try openStudyLineage(at: url)
            let ctx = ModelContext(container)

            let app = Target(displayName: "Instagram", urlScheme: "instagram://")
            ctx.insert(app)
            let study = Study(packId: "instagram", purchaseTxnId: "txn-1",
                              startsAt: startsAt, endsAt: endsAt,
                              state: .active, weekIndex: 1)
            ctx.insert(study)
            study.target = app
            studyId = study.id

            let entry = EntrySurvey(
                questionId1: "baseline_feel", answer1: "wrung out, usually",
                inputMethod1: InputMethod.spoken.rawValue)
            ctx.insert(entry)
            entry.study = study

            let closing = ClosingSurvey(
                sortOutcomes: ["gap": .less, "share": .same],
                anomalyAnswers: [.init(detectorId: .lateNight, text: "that was the fight")],
                intention: "leave the phone downstairs",
                shareCardQuoteId: nil)
            ctx.insert(closing)
            closing.study = study
            closing.intentionDoor = .windowHandoff

            let reach = Reach(target: app, at: startsAt.addingTimeInterval(3_600),
                              surface: Surface.appIntent.rawValue, intercepted: true,
                              reflection: "waiting for a reply", inputMethod: "typed")
            ctx.insert(reach)
            reach.clusterId = ClusterID.gap.rawValue
            reachId = reach.id
            try ctx.save()
        }

        let container = try openStudyLineage(at: url)
        let ctx = ModelContext(container)

        let study = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Study>()).first)
        XCTAssertEqual(study.id, studyId)
        XCTAssertEqual(study.packId, "instagram")
        XCTAssertEqual(study.purchaseTxnId, "txn-1")
        XCTAssertEqual(study.stateKind, .active)
        XCTAssertEqual(study.weekIndex, 1)
        XCTAssertEqual(study.startsAt, startsAt)
        XCTAssertEqual(study.endsAt, endsAt)
        XCTAssertEqual(study.target?.displayName, "Instagram")
        XCTAssertEqual(study.target?.studies.map(\.id), [studyId],
                       "the Target.studies inverse resolves")

        let entry = try XCTUnwrap(study.entrySurvey)
        XCTAssertEqual(entry.answer1, "wrung out, usually",
                       "the words survive being marked for cloud encryption")
        XCTAssertEqual(entry.baselineAnswers.map(\.questionId), ["baseline_feel"],
                       "the contract bridge skips the two unanswered slots")

        let closing = try XCTUnwrap(study.closingSurvey)
        XCTAssertEqual(closing.sortOutcomes, ["gap": .less, "share": .same],
                       "the sort decodes back through the frozen contract type")
        XCTAssertEqual(closing.anomalyAnswers?.map(\.text), ["that was the fight"])
        XCTAssertEqual(closing.intention, "leave the phone downstairs")
        XCTAssertEqual(closing.intentionDoor, .windowHandoff)

        let reach = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Reach>()).first)
        XCTAssertEqual(reach.id, reachId)
        XCTAssertEqual(reach.clusterId, ClusterID.gap.rawValue,
                       "a written classification survives reopen")
    }

    /// A reach is born unclassified — `nil`, not "unclassified", which is a
    /// desk verdict the row has not received yet (0080 finding 2).
    func testAFreshReachHasNoCluster() throws {
        let reach = Reach(at: Date(), intercepted: true, reflection: "bored")
        XCTAssertNil(reach.clusterId)
    }
}
