import XCTest
import SwiftData
@testable import AttentionMirror

/// The migration plan, proven against real on-disk stores: a populated
/// pre-0054 (V1) store opens under the current schema with reaches,
/// reflections, targets, and web targets intact — and the dropped dimensions
/// (opens, check-in answers, sensitivity, visits) simply gone — and a 0054-era
/// (V2) store gains its catalog keys (0061) without losing a row. These are
/// the tests that stand between "we added a migration plan" and "Ananta's
/// data actually survives".
@MainActor
final class MigrationTests: XCTestCase {

    /// A date no test run could produce on its own, so the `originalName`
    /// assertion below is a real proof: if the mapping breaks and SwiftData
    /// re-defaults `trackedSince`, the value comes back as "now" and the
    /// equality fails. (Asserting "sometime between test start and now" would
    /// pass either way — the bug this test exists to catch would sail through.)
    private static let v1TrackedSince = Date(timeIntervalSince1970: 1_690_000_000)

    func testV1StoreMigratesToCurrentWithoutLosingReachesOrWords() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("store.sqlite")
        defer { try? FileManager.default.removeItem(at: dir) }

        // ---- Write a V1 world: a target with reaches (one opened, one with
        // words, one sensitive), a web target with a visit, a check-in answer.
        try autoreleasepool {
            let v1Schema = Schema(versionedSchema: SchemaV1.self)
            let v1 = try ModelContainer(
                for: v1Schema,
                configurations: [ModelConfiguration(schema: v1Schema, url: url)])
            let ctx = ModelContext(v1)

            let app = SchemaV1.Target(displayName: "Instagram", urlScheme: "instagram://",
                                      isSensitive: true, isPro: true, sortOrder: 0)
            app.createdAt = Self.v1TrackedSince   // backdated: see the note above
            ctx.insert(app)

            let opened = SchemaV1.Reach(target: app, at: Date(timeIntervalSince1970: 1_700_000_000),
                                        surface: "appIntent", intercepted: true,
                                        reflection: "bored on the couch",
                                        inputMethod: "typed", isSensitive: true)
            ctx.insert(opened)
            let open = SchemaV1.Open(at: opened.at.addingTimeInterval(3))
            open.reach = opened
            ctx.insert(open)

            let walkedAway = SchemaV1.Reach(target: app, at: Date(timeIntervalSince1970: 1_700_003_600),
                                            surface: "appIntent", intercepted: true)
            ctx.insert(walkedAway)

            let site = SchemaV1.WebTarget(host: "reddit.com", displayName: "Reddit")
            site.createdAt = Self.v1TrackedSince
            ctx.insert(site)
            let visit = SchemaV1.WebVisit(webTarget: site, startedAt: Date(),
                                          seconds: 120, sliceCount: 3, endedReason: "hidden")
            ctx.insert(visit)
            let webReach = SchemaV1.Reach(webTarget: site, at: Date(timeIntervalSince1970: 1_700_007_200),
                                          surface: "safariExt", intercepted: true,
                                          reflection: "doomscrolling again", inputMethod: "typed")
            ctx.insert(webReach)

            ctx.insert(SchemaV1.CheckInResponse(itemId: "ds.now", packId: "doomscroll",
                                                value: "yes", status: "answered"))
            try ctx.save()   // the check-in row exists in V1; its entity is gone in V2
        }

        // ---- Reopen under the current schema with the plan (V1 → V2 → V3).
        // No reset, no crash, data present.
        let currentSchema = Schema(versionedSchema: SchemaV3.self)
        let current = try ModelContainer(
            for: currentSchema,
            migrationPlan: MirrorMigrationPlan.self,
            configurations: [ModelConfiguration(schema: currentSchema, url: url)])
        let ctx = ModelContext(current)

        let targets = try ctx.fetch(FetchDescriptor<Target>())
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets.first?.displayName, "Instagram")
        XCTAssertEqual(targets.first?.urlScheme, "instagram://",
                       "the deep-link scheme survives, so the return trip keeps working")
        XCTAssertEqual(targets.first?.catalogKey, "instagram",
                       "the V2→V3 stage backfills the frozen key straight through the chain")
        XCTAssertEqual(targets.first?.trackedSince, Self.v1TrackedSince,
                       "V1's createdAt value maps onto trackedSince (originalName)")
        XCTAssertEqual(targets.first?.isPro, true,
                       "the entitlement seam survives the migration too")

        let reaches = try ctx.fetch(FetchDescriptor<Reach>(sortBy: [SortDescriptor(\.at)]))
        XCTAssertEqual(reaches.count, 3, "every reach survives, opened or not, app or web")
        XCTAssertEqual(reaches.first?.reflection, "bored on the couch",
                       "the words are the data — they must survive")
        XCTAssertEqual(reaches.last?.webTarget?.host, "reddit.com",
                       "web reach keeps its site relationship")
        XCTAssertEqual(reaches.first?.target?.id, targets.first?.id,
                       "reach→target relationship survives")

        let sites = try ctx.fetch(FetchDescriptor<WebTarget>())
        XCTAssertEqual(sites.map(\.host), ["reddit.com"])
        XCTAssertEqual(sites.first?.trackedSince, Self.v1TrackedSince,
                       "web targets carry their tracked-since across too")
    }

    /// The 0061 stage on its own: a 0054-era (V2) store — one catalog target, one
    /// grandfathered custom target, reaches on both — opens under V3 with the
    /// catalog key backfilled from the scheme, the custom target left keyless,
    /// and every reach and word intact.
    func testV2StoreMigratesToV3BackfillingCatalogKeys() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("store.sqlite")
        defer { try? FileManager.default.removeItem(at: dir) }

        try autoreleasepool {
            let v2Schema = Schema(versionedSchema: SchemaV2.self)
            let v2 = try ModelContainer(
                for: v2Schema,
                configurations: [ModelConfiguration(schema: v2Schema, url: url)])
            let ctx = ModelContext(v2)

            let catalog = SchemaV2.Target(displayName: "X", urlScheme: "twitter://",
                                          sortOrder: 0)
            ctx.insert(catalog)
            let custom = SchemaV2.Target(displayName: "My Custom App",
                                         urlScheme: "customapp://", sortOrder: 1)
            ctx.insert(custom)

            ctx.insert(SchemaV2.Reach(target: catalog,
                                      at: Date(timeIntervalSince1970: 1_710_000_000),
                                      intercepted: true,
                                      reflection: "checking replies again",
                                      inputMethod: "typed"))
            ctx.insert(SchemaV2.Reach(target: custom,
                                      at: Date(timeIntervalSince1970: 1_710_003_600),
                                      intercepted: false))
            try ctx.save()
        }

        let v3Schema = Schema(versionedSchema: SchemaV3.self)
        let v3 = try ModelContainer(
            for: v3Schema,
            migrationPlan: MirrorMigrationPlan.self,
            configurations: [ModelConfiguration(schema: v3Schema, url: url)])
        let ctx = ModelContext(v3)

        let targets = try ctx.fetch(FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))
        XCTAssertEqual(targets.count, 2)
        XCTAssertEqual(targets.first?.catalogKey, "x",
                       "the scheme 'twitter://' backfills the frozen key 'x' — the key " +
                       "is the historical token, whatever the app is displayed as")
        XCTAssertNil(targets.last?.catalogKey,
                     "a grandfathered custom target has no catalog entry and stays " +
                     "keyless (it keeps binding by UUID string)")

        let reaches = try ctx.fetch(FetchDescriptor<Reach>(sortBy: [SortDescriptor(\.at)]))
        XCTAssertEqual(reaches.count, 2, "every reach survives the stage")
        XCTAssertEqual(reaches.first?.reflection, "checking replies again")
        XCTAssertEqual(reaches.first?.target?.catalogKey, "x",
                       "reach→target relationship survives and sees the backfilled key")
    }
}
