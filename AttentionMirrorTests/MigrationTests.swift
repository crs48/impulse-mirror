import XCTest
import SwiftData
@testable import AttentionMirror

/// The migration plan, proven against real on-disk stores.
///
/// Two eras, two proofs, plus a guard:
///
/// - **V1 → V3** (0054's plan, now chained through 0065's): a populated
///   pre-0054 store opens under the live schema with reaches, reflections,
///   targets, and web targets intact — and the dropped dimensions (opens,
///   check-in answers, sensitivity, visits) simply gone.
/// - **V2 → V3** (0065): a 0054-era store opens under the CloudKit-legal
///   schema unchanged. This is the path almost every real store will take.
/// - **V3 → V4** (0070): a 0065-era store gains its catalog keys — the frozen
///   Shortcuts wire tokens — backfilled from schemes, custom targets keyless.
/// - **The live schema stays CloudKit-legal**: a structural assertion, so the
///   requirements are enforced by the test suite rather than remembered.
///
/// This is the suite that stands between "we added a migration plan" and
/// "Ananta's data actually survives".
@MainActor
final class MigrationTests: XCTestCase {

    /// A date no test run could produce on its own, so the `originalName`
    /// assertion below is a real proof: if the mapping breaks and SwiftData
    /// re-defaults `trackedSince`, the value comes back as "now" and the
    /// equality fails. (Asserting "sometime between test start and now" would
    /// pass either way — the bug this test exists to catch would sail through.)
    private static let v1TrackedSince = Date(timeIntervalSince1970: 1_690_000_000)

    // MARK: - Seeding rule
    //
    // **Insert first, then wire relationships — never pass one to a frozen
    // model's `init`.** Both seeds below look like they could be terser (and
    // were, until this comment): `SchemaV2.Reach(target: app, …)` reads better
    // than an insert followed by an assignment. It is also nondeterministically
    // wrong, and it is what made this suite fail locally while CI stayed green.
    //
    // Four `@Model` classes named `Target` (and four named `Reach`) are
    // registered in this process — `SchemaV1`'s, `SchemaV2`'s, `SchemaV3`'s,
    // and the live ones. A relationship assigned to an object that is not yet registered with
    // a `ModelContext` is held aside and transferred on `insert`, and that
    // transfer resolves the destination entity by *name*, which is ambiguous
    // here. Measured on an iPhone 16 Pro simulator (iOS 26): seeding with the
    // relationship in `init` produced the right link in 8 of 25 runs, inserting
    // first and assigning after in 25 of 25. Repeating the measurement with no
    // migration in the picture at all was equally bad, which is what rules the
    // migration — the thing this suite exists to prove — out as the culprit.
    //
    // This is a property of the *frozen* schema classes, not of SwiftData
    // generally: the live models are unambiguous, and the identical
    // construct-then-insert shape in `QuickReflectionView`, `WebReflectionView`
    // and `SilentOpen` measured 25 of 25. Production is not affected and does
    // not need this dance.

    /// Sweep the stores the *previous* run left behind, before this run opens
    /// anything.
    ///
    /// Deliberately not a teardown block, which is what this replaces. A
    /// `ModelContainer` has no close, and its SQLite file handles outlive the
    /// last reference to it, so deleting the directory at teardown unlinks files
    /// the store still has open — every run of this suite printed three
    /// `BUG IN CLIENT OF libsqlite3.dylib: database integrity compromised`
    /// lines for it. Nothing was actually lost (each test gets its own
    /// directory, and the assertions have all run by then), but this is the
    /// suite where an alarming log line people learn to scroll past is most
    /// expensive. At class setup no container of ours is open and last run's
    /// process is dead, so the same cleanup is free of the violation.
    override class func setUp() {
        super.setUp()
        let fm = FileManager.default
        let leftovers = (try? fm.contentsOfDirectory(at: fm.temporaryDirectory,
                                                     includingPropertiesForKeys: nil)) ?? []
        for dir in leftovers where dir.lastPathComponent.hasPrefix("migration-") {
            try? fm.removeItem(at: dir)
        }
    }

    /// A fresh directory + store URL. Removed by the next run's `setUp`, not by
    /// a teardown block — see above.
    private func makeStoreURL() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("store.sqlite")
    }

    /// Open `url` under the live schema, through the plan — the thing every
    /// migration test is ultimately asserting works.
    private func openLive(at url: URL) throws -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: MirrorMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, url: url)])
        return ModelContext(container)
    }

    // MARK: - V1 → V3

    func testV1StoreMigratesToLiveSchemaWithoutLosingReachesOrWords() throws {
        let url = try makeStoreURL()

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

            // Insert before wiring, every time — see the seeding rule above.
            let opened = SchemaV1.Reach(at: Date(timeIntervalSince1970: 1_700_000_000),
                                        surface: "appIntent", intercepted: true,
                                        reflection: "bored on the couch",
                                        inputMethod: "typed", isSensitive: true)
            ctx.insert(opened)
            opened.target = app

            let open = SchemaV1.Open(at: opened.at.addingTimeInterval(3))
            ctx.insert(open)
            open.reach = opened

            let walkedAway = SchemaV1.Reach(at: Date(timeIntervalSince1970: 1_700_003_600),
                                            surface: "appIntent", intercepted: true)
            ctx.insert(walkedAway)
            walkedAway.target = app

            let site = SchemaV1.WebTarget(host: "reddit.com", displayName: "Reddit")
            site.createdAt = Self.v1TrackedSince
            ctx.insert(site)

            let visit = SchemaV1.WebVisit(webTarget: nil, startedAt: Date(),
                                          seconds: 120, sliceCount: 3, endedReason: "hidden")
            ctx.insert(visit)
            visit.webTarget = site

            let webReach = SchemaV1.Reach(at: Date(timeIntervalSince1970: 1_700_007_200),
                                          surface: "safariExt", intercepted: true,
                                          reflection: "doomscrolling again", inputMethod: "typed")
            ctx.insert(webReach)
            webReach.webTarget = site

            ctx.insert(SchemaV1.CheckInResponse(itemId: "ds.now", packId: "doomscroll",
                                                value: "yes", status: "answered"))
            try ctx.save()   // the check-in row exists in V1; its entity is gone in V2

            // Guard the fixture before trusting anything it proves: a seed whose
            // relationships never landed would fail the assertions below exactly
            // as if the migration had dropped them, which is the misreading this
            // suite spent a long time producing.
            XCTAssertEqual(app.reaches.count, 2, "fixture: reach→target links must be written")
            XCTAssertEqual(webReach.webTarget?.host, "reddit.com",
                           "fixture: the web reach's site link must be written")
        }

        // ---- Reopen under the live schema with the plan, which now runs TWO
        // stages back to back. No reset, no crash, data present.
        let ctx = try openLive(at: url)

        let targets = try ctx.fetch(FetchDescriptor<Target>())
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets.first?.displayName, "Instagram")
        XCTAssertEqual(targets.first?.urlScheme, "instagram://",
                       "the automation-facing identity survives, so Shortcuts keep working")
        XCTAssertEqual(targets.first?.trackedSince, Self.v1TrackedSince,
                       "V1's createdAt value maps onto trackedSince (originalName)")
        XCTAssertEqual(targets.first?.isPro, true,
                       "the entitlement seam survives the migration too")
        XCTAssertEqual(targets.first?.catalogKey, "instagram",
                       "the V3→V4 stage backfills the frozen key through the whole chain")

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

    // MARK: - V2 → V3

    /// The path nearly every real store takes: written by a shipping 0054-era
    /// build, reopened under the CloudKit-legal schema. Dropping a uniqueness
    /// constraint, adding schema defaults, declaring an inverse, and flagging a
    /// field for cloud encryption must all be invisible to the data.
    func testV2StoreMigratesToLiveSchemaUnchanged() throws {
        let url = try makeStoreURL()
        let trackedSince = Date(timeIntervalSince1970: 1_720_000_000)
        var appId: UUID!
        var siteId: UUID!

        try autoreleasepool {
            let v2Schema = Schema(versionedSchema: SchemaV2.self)
            let v2 = try ModelContainer(
                for: v2Schema,
                configurations: [ModelConfiguration(schema: v2Schema, url: url)])
            let ctx = ModelContext(v2)

            let app = SchemaV2.Target(displayName: "Instagram", urlScheme: "instagram://",
                                      sfSymbol: "camera", isPro: true, sortOrder: 2,
                                      bundleIdentifier: "com.burbn.instagram")
            app.trackedSince = trackedSince
            appId = app.id
            ctx.insert(app)

            // Insert before wiring, every time — see the seeding rule above.
            let reflected = SchemaV2.Reach(at: Date(timeIntervalSince1970: 1_721_000_000),
                                           surface: "appIntent", intercepted: true,
                                           reflection: "avoiding the thing I said I'd do",
                                           inputMethod: "spoken")
            ctx.insert(reflected)
            reflected.target = app

            // A paused slide-through: intercepted == false, no words. The one
            // row that proves `intercepted` did not get re-defaulted to its
            // new schema default of `true`.
            let slidThrough = SchemaV2.Reach(at: Date(timeIntervalSince1970: 1_721_003_600),
                                             surface: "appIntent", intercepted: false)
            ctx.insert(slidThrough)
            slidThrough.target = app

            let site = SchemaV2.WebTarget(host: "reddit.com", displayName: "Reddit",
                                          matchScope: "page", path: "/r/all",
                                          isTracked: false, sortOrder: 1)
            site.trackedSince = trackedSince
            siteId = site.id
            ctx.insert(site)

            let webReach = SchemaV2.Reach(at: Date(timeIntervalSince1970: 1_721_007_200),
                                          surface: "safariExt", intercepted: true,
                                          reflection: "just one more scroll", inputMethod: "typed")
            ctx.insert(webReach)
            webReach.webTarget = site
            try ctx.save()

            // Same fixture guard as the V1 seed, same reason.
            XCTAssertEqual(app.reaches.count, 2, "fixture: reach→target links must be written")
            XCTAssertEqual(webReach.webTarget?.host, "reddit.com",
                           "fixture: the web reach's site link must be written")
        }

        let ctx = try openLive(at: url)

        let targets = try ctx.fetch(FetchDescriptor<Target>())
        XCTAssertEqual(targets.count, 1)
        let app = try XCTUnwrap(targets.first)
        XCTAssertEqual(app.id, appId,
                       "the Shortcuts-facing UUID is unchanged — automations keep resolving")
        XCTAssertEqual(app.displayName, "Instagram")
        XCTAssertEqual(app.urlScheme, "instagram://")
        XCTAssertEqual(app.sfSymbol, "camera", "not re-defaulted to app.dashed")
        XCTAssertEqual(app.isPro, true)
        XCTAssertEqual(app.sortOrder, 2, "not re-defaulted to 0")
        XCTAssertEqual(app.bundleIdentifier, "com.burbn.instagram")
        XCTAssertEqual(app.trackedSince, trackedSince)
        XCTAssertEqual(app.catalogKey, "instagram", "the V3→V4 backfill lands here too")
        XCTAssertEqual(app.reaches.count, 2, "the target→reaches inverse still resolves")

        let reaches = try ctx.fetch(FetchDescriptor<Reach>(sortBy: [SortDescriptor(\.at)]))
        XCTAssertEqual(reaches.count, 3)
        XCTAssertEqual(reaches.map(\.reflection),
                       ["avoiding the thing I said I'd do", nil, "just one more scroll"],
                       "the words survive being marked for cloud encryption")
        XCTAssertEqual(reaches.map(\.intercepted), [true, false, true],
                       "a false `intercepted` is not overwritten by the new schema default")
        XCTAssertEqual(reaches[0].inputMethod, "spoken")
        XCTAssertEqual(reaches[0].target?.id, appId)

        let sites = try ctx.fetch(FetchDescriptor<WebTarget>())
        let site = try XCTUnwrap(sites.first)
        XCTAssertEqual(site.id, siteId)
        XCTAssertEqual(site.host, "reddit.com")
        XCTAssertEqual(site.matchScope, "page", "not re-defaulted to domain")
        XCTAssertEqual(site.path, "/r/all")
        XCTAssertEqual(site.isTracked, false, "an untracked site stays untracked")
        XCTAssertEqual(site.sortOrder, 1)
        XCTAssertEqual(site.trackedSince, trackedSince)
        XCTAssertEqual(site.reaches.map(\.reflection), ["just one more scroll"],
                       "the newly-declared webTarget→reaches inverse resolves over existing rows")
        XCTAssertEqual(reaches[2].webTarget?.id, siteId,
                       "and the forward direction is untouched")
    }

    // MARK: - V3 → V4

    /// The 0070 stage on its own: a 0065-era (V3) store — one catalog target,
    /// one grandfathered custom target, reaches on both — opens under V4 with
    /// the catalog key backfilled from the scheme, the custom target left
    /// keyless, and every reach and word intact.
    func testV3StoreMigratesToV4BackfillingCatalogKeys() throws {
        let url = try makeStoreURL()

        try autoreleasepool {
            let v3Schema = Schema(versionedSchema: SchemaV3.self)
            let v3 = try ModelContainer(
                for: v3Schema,
                configurations: [ModelConfiguration(schema: v3Schema, url: url)])
            let ctx = ModelContext(v3)

            let catalog = SchemaV3.Target(displayName: "X", urlScheme: "twitter://",
                                          sortOrder: 0)
            ctx.insert(catalog)
            let custom = SchemaV3.Target(displayName: "My Custom App",
                                         urlScheme: "customapp://", sortOrder: 1)
            ctx.insert(custom)

            // Insert before wiring, every time — see the seeding rule above.
            let catalogReach = SchemaV3.Reach(at: Date(timeIntervalSince1970: 1_710_000_000),
                                              intercepted: true,
                                              reflection: "checking replies again",
                                              inputMethod: "typed")
            ctx.insert(catalogReach)
            catalogReach.target = catalog

            let customReach = SchemaV3.Reach(at: Date(timeIntervalSince1970: 1_710_003_600),
                                             intercepted: false)
            ctx.insert(customReach)
            customReach.target = custom
            try ctx.save()

            // Same fixture guard as the V1/V2 seeds, same reason.
            XCTAssertEqual(catalog.reaches.count, 1, "fixture: reach→target links must be written")
            XCTAssertEqual(custom.reaches.count, 1, "fixture: reach→target links must be written")
        }

        let ctx = try openLive(at: url)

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

    // MARK: - The live schema stays CloudKit-legal

    /// CloudKit's admission requirements, asserted rather than remembered
    /// (0065). A container built from a schema that breaks any of these
    /// refuses to open once `cloudKitDatabase:` is set — which would be
    /// discovered at sync-enablement time, long after the offending change
    /// landed. Failing here instead makes the cost visible in the PR that
    /// causes it.
    func testLiveSchemaMeetsCloudKitRequirements() throws {
        let schema = Schema(versionedSchema: SchemaV4.self)

        for entity in schema.entities {
            XCTAssertTrue(entity.uniquenessConstraints.isEmpty,
                          """
                          \(entity.name) declares a uniqueness constraint. CloudKit \
                          cannot enforce uniqueness across devices and refuses the \
                          schema outright — dedupe by natural key in app code instead \
                          (see WebIngest/TrackedSitesView/TrackedAppsView).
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

    /// The user's words are the field that must never be readable in iCloud,
    /// and encryption cannot be added to a field after its schema reaches
    /// CloudKit production. Pinned here so it cannot be quietly dropped.
    func testReflectionTextIsMarkedForCloudEncryption() throws {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let reach = try XCTUnwrap(schema.entities.first { $0.name == "Reach" })
        let reflection = try XCTUnwrap(reach.attributes.first { $0.name == "reflection" })
        XCTAssertTrue(reflection.options.contains(.allowsCloudEncryption),
                      "Reach.reflection must stay cloud-encrypted — see SchemaV3/V4")
    }
}
