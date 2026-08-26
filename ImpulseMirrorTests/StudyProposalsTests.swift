import XCTest
import SwiftData
@testable import ImpulseMirror

/// `StudyProposalsStore` (Wave 3.5) — the durable hand-off between the wake's
/// phase A and the closing UI — plus the host-level half of the fix: the
/// closing host's context assembly reads the persisted pile proposals into
/// the sort and the persisted top quotes into the D3 pick, and degrades to
/// the self-skipping stages when no proposals exist.
@MainActor
final class StudyProposalsTests: XCTestCase {

    private var dir: URL!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("study-proposals-\(UUID().uuidString)")
    }

    private func pile(id: String = "pile-1", parent: ClusterID = .gap,
                      name: String, members: [UUID]) -> WeekInstance.Pile {
        WeekInstance.Pile(id: id, parentClusterId: parent, name: name,
                          reflectionIds: members)
    }

    // MARK: - The store (StudyReportStore's conventions)

    func testProposalsRoundTripThroughAFreshStore() throws {
        let studyId = UUID()
        let quoteId = UUID()
        let stored = StoredStudyProposals(
            studyId: studyId, generatedAt: Date(),
            piles: [pile(name: "waiting for the build",
                         members: [UUID(), UUID()])],
            quotes: WeekInstance.Quotes(top: [quoteId], perCluster: nil))
        try StudyProposalsStore(directory: dir).save(stored)

        // The force-quit read: a fresh store over the same directory.
        let reread = StudyProposalsStore(directory: dir)
        XCTAssertEqual(reread.proposals(for: studyId), stored)
        XCTAssertNil(reread.proposals(for: UUID()), "unknown study reads nil")
    }

    func testAnEmptyRecordIsARecord() throws {
        // The dead-credit latch: nil piles, nil quotes — present, not absent.
        let studyId = UUID()
        try StudyProposalsStore(directory: dir).save(
            StoredStudyProposals(studyId: studyId, generatedAt: Date(),
                                 piles: nil, quotes: nil))
        let latch = StudyProposalsStore(directory: dir).proposals(for: studyId)
        XCTAssertNotNil(latch)
        XCTAssertNil(latch?.piles)
        XCTAssertNil(latch?.quotes)
    }

    func testSavingOverwritesTheSameStudysRecord() throws {
        let studyId = UUID()
        let store = StudyProposalsStore(directory: dir)
        try store.save(StoredStudyProposals(studyId: studyId, generatedAt: Date(),
                                            piles: nil, quotes: nil))
        let quotes = WeekInstance.Quotes(top: [UUID()], perCluster: nil)
        try store.save(StoredStudyProposals(studyId: studyId, generatedAt: Date(),
                                            piles: nil, quotes: quotes))
        let reread = StudyProposalsStore(directory: dir)
        XCTAssertEqual(reread.proposals(for: studyId)?.quotes, quotes)
    }

    /// Read-or-skip, never delete (the report store's rule, minus even the
    /// purge): a file this build cannot decode is skipped and left standing.
    func testAnUnreadableFileIsSkippedNotDeleted() throws {
        let store = StudyProposalsStore(directory: dir)
        let good = StoredStudyProposals(studyId: UUID(), generatedAt: Date(),
                                        piles: nil, quotes: nil)
        try store.save(good)
        let garbage = dir.appendingPathComponent("proposals-garbage.json")
        try Data("not json".utf8).write(to: garbage)

        let reread = StudyProposalsStore(directory: dir)
        XCTAssertNotNil(reread.proposals(for: good.studyId),
                        "the good file still reads")
        XCTAssertTrue(FileManager.default.fileExists(atPath: garbage.path),
                      "the bad file is skipped, never deleted")
    }

    /// A save that cannot reach disk THROWS (0051): phase A must read it as
    /// "did not happen" and re-ask, never latch idempotency in memory only.
    func testAFailedSaveThrows() throws {
        // Occupy the store's directory path with a FILE so nothing can write
        // beneath it.
        try Data().write(to: dir)
        let store = StudyProposalsStore(directory: dir)
        XCTAssertThrowsError(try store.save(
            StoredStudyProposals(studyId: UUID(), generatedAt: Date(),
                                 piles: nil, quotes: nil)))
    }

    // MARK: - The closing host consumes the proposals

    /// Seed a closingDue study whose rows already carry cluster ids (what
    /// phase A leaves behind), so the host-level assertions isolate the
    /// proposals hand-off.
    private func seedClosingDueStudy(ctx: ModelContext)
        throws -> (study: Study, reaches: [Reach]) {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        func date(_ s: String) -> Date { df.date(from: s)! }

        let store = StudyStore(context: ctx)
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = try store.start(target: target, packId: "instagram",
                                    purchaseTxnId: "txn-host")
        try store.markConfigured(study)
        try store.begin(study, now: date("2026-08-17 09:00"))

        var rows: [Reach] = []
        for (day, time, text, cluster) in [
            (17, "08:12", "line at the pharmacy is not moving", "gap"),
            (18, "13:40", "avoiding the deck I owe marketing", "avoid"),
            (20, "09:30", "waiting for the build to finish", "gap"),
        ] {
            let reach = Reach(target: target, at: date("2026-08-\(day) \(time)"),
                              intercepted: true, reflection: text,
                              inputMethod: InputMethod.typed.rawValue)
            reach.clusterId = cluster
            ctx.insert(reach)
            rows.append(reach)
        }
        store.markClosingDueIfEnded(now: date("2026-08-24 10:00"))
        try ctx.save()
        return (study, rows)
    }

    /// The fix, seen from the host: `ClosingHostView.assembleContext` loads
    /// the persisted proposals, so the sort has the desk's pile among its
    /// units and D3 offers the desk's top quote.
    func testTheHostPassesPersistedPilesAndQuotesIntoTheFlow() throws {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema,
                                                isStoredInMemoryOnly: true)])
        let ctx = ModelContext(container)
        let (study, rows) = try seedClosingDueStudy(ctx: ctx)
        let packs = StudyPackLibrary(baseURL: StudyTestData.repoURL("Packs"))

        let store = StudyProposalsStore(directory: dir)
        try store.save(StoredStudyProposals(
            studyId: study.id, generatedAt: Date(),
            piles: [pile(name: "waiting for the build",
                         members: [rows[0].id, rows[2].id])],
            quotes: WeekInstance.Quotes(top: [rows[2].id], perCluster: nil)))

        let context = try XCTUnwrap(ClosingHostView.assembleContext(
            studyId: study.id, ctx: ctx, packs: packs, proposals: store))

        XCTAssertTrue(context.units.contains { $0.id == "pile-1"
            && $0.name == "waiting for the build" && $0.count == 2 },
            "the desk's pile proposal reaches the sort")
        XCTAssertEqual(context.quoteOptions.map(\.id), [rows[2].id],
                       "the desk's top quote reaches the D3 pick")
        XCTAssertEqual(context.quoteOptions.first?.text,
                       "waiting for the build to finish", "verbatim, always")

        // And without proposals the desk's contributions are honestly absent:
        // no pile unit, no quote options (D3 self-skips). The cluster tails
        // still sort — the rows carry their ids either way.
        let empty = StudyProposalsStore(directory: FileManager.default
            .temporaryDirectory
            .appendingPathComponent("study-proposals-empty-\(UUID().uuidString)"))
        let degraded = try XCTUnwrap(ClosingHostView.assembleContext(
            studyId: study.id, ctx: ctx, packs: packs, proposals: empty))
        XCTAssertFalse(degraded.units.contains { $0.id == "pile-1" },
                       "no proposals, no pile unit")
        XCTAssertTrue(degraded.quoteOptions.isEmpty)
        XCTAssertEqual(degraded.reasonsCount, 3,
                       "the intro's headline number never degrades")
    }
}
