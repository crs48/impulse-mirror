import XCTest
import SwiftData
@testable import ImpulseMirror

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
/// - **V4 → V5** (0090): a 0077-era store gains the optional style column —
///   nil reads as the shipped behaviour, so nothing backfills.
/// - **V5 → V6** (0091): the store gains its catalog keys — the frozen
///   Shortcuts wire tokens — reconciled from schemes, custom targets keyless.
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
    // Six `@Model` classes named `Target` (and six named `Reach`) are
    // registered in this process — `SchemaV1`'s through `SchemaV5`'s frozen
    // copies, and the live ones. A relationship assigned to an object that is not yet registered with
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
        let schema = Schema(versionedSchema: SchemaV6.self)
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
        // 0077 — the window backfill is the last stage of the chain, so the
        // OLDEST stores have to come out of it observed too. A V1 store that
        // migrated all the way here with no periods would render every one of
        // its days as "nobody was looking".
        XCTAssertEqual(targets.first?.periods.count, 1,
                       "a V1 store gains its observation window at the end of the chain")
        XCTAssertEqual(targets.first?.firstObserved, Self.v1TrackedSince)
        XCTAssertEqual(targets.first?.isPro, true,
                       "the entitlement seam survives the migration too")
        XCTAssertEqual(targets.first?.catalogKey, "instagram",
                       "the V5→V6 stage backfills the frozen key through the whole chain")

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
        XCTAssertEqual(app.catalogKey, "instagram", "the V5→V6 backfill lands here too")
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

    // MARK: - V5 → V6

    /// The 0091 stage on its own: a 0090-era (V5) store — one catalog target,
    /// one grandfathered custom target, reaches on both — opens under V6 with
    /// the catalog key backfilled from the scheme, the custom target left
    /// keyless, and every reach and word intact.
    func testV5StoreMigratesToV6BackfillingCatalogKeys() throws {
        let url = try makeStoreURL()

        try autoreleasepool {
            let v5Schema = Schema(versionedSchema: SchemaV5.self)
            let v5 = try ModelContainer(
                for: v5Schema,
                configurations: [ModelConfiguration(schema: v5Schema, url: url)])
            let ctx = ModelContext(v5)

            let catalog = SchemaV5.Target(displayName: "X", urlScheme: "twitter://",
                                          sortOrder: 0)
            ctx.insert(catalog)
            let custom = SchemaV5.Target(displayName: "My Custom App",
                                         urlScheme: "customapp://", sortOrder: 1)
            ctx.insert(custom)
            // The pre-0059 custom-app form did a bare insert with no scheme
            // dedupe, so a real store can hold a second row with a catalog
            // scheme. The stamp must land on the tracked row only — a key on
            // this tombstone would make the binding silently inert (0076).
            let duplicate = SchemaV5.Target(displayName: "Old Custom Twitter",
                                            urlScheme: "twitter://",
                                            isTracked: false, sortOrder: 2)
            ctx.insert(duplicate)

            // Insert before wiring, every time — see the seeding rule above.
            let catalogReach = SchemaV5.Reach(at: Date(timeIntervalSince1970: 1_710_000_000),
                                              intercepted: true,
                                              reflection: "checking replies again",
                                              inputMethod: "typed")
            ctx.insert(catalogReach)
            catalogReach.target = catalog

            let customReach = SchemaV5.Reach(at: Date(timeIntervalSince1970: 1_710_003_600),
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
        XCTAssertEqual(targets.count, 3)
        XCTAssertEqual(targets[0].catalogKey, "x",
                       "the scheme 'twitter://' backfills the frozen key 'x' — the key " +
                       "is the historical token, whatever the app is displayed as")
        XCTAssertNil(targets[1].catalogKey,
                     "a grandfathered custom target has no catalog entry and stays " +
                     "keyless (it keeps binding by UUID string)")
        XCTAssertNil(targets[2].catalogKey,
                     "one key, one row: the untracked duplicate-scheme tombstone is " +
                     "not stamped, so a binding on 'x' can never resolve to it")

        let reaches = try ctx.fetch(FetchDescriptor<Reach>(sortBy: [SortDescriptor(\.at)]))
        XCTAssertEqual(reaches.count, 2, "every reach survives the stage")
        XCTAssertEqual(reaches.first?.reflection, "checking replies again")
        XCTAssertEqual(reaches.first?.target?.catalogKey, "x",
                       "reach→target relationship survives and sees the backfilled key")
    }

    // MARK: - The catalog-key reconcile (0091)

    /// The reconcile enforces one row per key and never flaps: a duplicate
    /// carrier loses its key to the tracked row, and once placed, a key stays
    /// put across re-runs even as tracking states change.
    func testCatalogKeyReconcileClearsDuplicatesAndDoesNotFlap() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let ctx = ModelContext(container)

        // A store stamped by the pre-reconcile build: the untracked tombstone
        // carries the key, the real tracked row is keyless.
        let tombstone = Target(displayName: "Old X", urlScheme: "twitter://",
                               catalogKey: "x", isTracked: false, sortOrder: 0)
        ctx.insert(tombstone)
        let real = Target(displayName: "X", urlScheme: "twitter://",
                          isTracked: true, sortOrder: 1)
        ctx.insert(real)
        try ctx.save()

        CatalogKeyBackfill.run(in: ctx, failureDetail: "test")
        XCTAssertEqual(real.catalogKey, "x", "the tracked row wins the key")
        XCTAssertNil(tombstone.catalogKey, "the duplicate carrier is cleared, not papered over")

        // Stability: the user removes the real mirror. Re-running must NOT
        // migrate the key back to the tombstone — the carrier keeps it.
        real.isTracked = false
        CatalogKeyBackfill.run(in: ctx, failureDetail: "test")
        XCTAssertEqual(real.catalogKey, "x", "a placed key does not flap when tracking flips")
        XCTAssertNil(tombstone.catalogKey)
    }

    // MARK: - The live schema stays CloudKit-legal

    /// CloudKit's admission requirements, asserted rather than remembered
    /// (0065). A container built from a schema that breaks any of these
    /// refuses to open once `cloudKitDatabase:` is set — which would be
    /// discovered at sync-enablement time, long after the offending change
    /// landed. Failing here instead makes the cost visible in the PR that
    /// causes it.

    // MARK: - V3 → V4 (0077): observation windows are reconstructed

    /// The first migration that BACKFILLS. A V4 store with no periods would
    /// read as "never observed" for every app the user has, which contradicts
    /// their own reaches — a reach is proof somebody was watching.
    ///
    /// All three backfill cases in one store, because the rule is a single
    /// `if`/`else if` and the interesting part is which branch each row lands
    /// in:
    ///   - tracked            → one OPEN window from `trackedSince`
    ///   - untracked, reaches → one CLOSED window ending at the last reach
    ///   - untracked, none    → no window at all
    func testV3StoreGainsReconstructedObservationWindows() throws {
        let url = try makeStoreURL()
        let trackedSince = Date(timeIntervalSince1970: 1_720_000_000)
        let lastReach = Date(timeIntervalSince1970: 1_721_003_600)
        var liveId: UUID!
        var removedId: UUID!
        var neverUsedId: UUID!

        try autoreleasepool {
            let v3Schema = Schema(versionedSchema: SchemaV3.self)
            let v3 = try ModelContainer(
                for: v3Schema,
                configurations: [ModelConfiguration(schema: v3Schema, url: url)])
            let ctx = ModelContext(v3)

            let live = SchemaV3.Target(displayName: "Instagram", urlScheme: "instagram://")
            live.trackedSince = trackedSince
            liveId = live.id
            ctx.insert(live)

            let removed = SchemaV3.Target(displayName: "Reddit", urlScheme: "reddit://",
                                          isTracked: false)
            removed.trackedSince = trackedSince
            removedId = removed.id
            ctx.insert(removed)

            // Insert before wiring, every time — see the seeding rule above.
            let early = SchemaV3.Reach(at: Date(timeIntervalSince1970: 1_721_000_000),
                                       surface: "appIntent", intercepted: true)
            ctx.insert(early)
            early.target = removed
            let late = SchemaV3.Reach(at: lastReach, surface: "appIntent", intercepted: true)
            ctx.insert(late)
            late.target = removed

            let neverUsed = SchemaV3.Target(displayName: "Slack", urlScheme: "slack://",
                                            isTracked: false)
            neverUsed.trackedSince = trackedSince
            neverUsedId = neverUsed.id
            ctx.insert(neverUsed)

            try ctx.save()
        }

        let ctx = try openLive(at: url)
        let targets = try ctx.fetch(FetchDescriptor<Target>())
        XCTAssertEqual(targets.count, 3, "no row is lost to the backfill")

        let live = try XCTUnwrap(targets.first { $0.id == liveId })
        XCTAssertEqual(live.periods.count, 1)
        XCTAssertEqual(live.periods.first?.start, trackedSince)
        XCTAssertNil(live.periods.first?.end, "a tracked app is still being watched")
        XCTAssertTrue(live.observed(at: Date()))

        let removed = try XCTUnwrap(targets.first { $0.id == removedId })
        XCTAssertEqual(removed.periods.count, 1)
        XCTAssertEqual(removed.periods.first?.start, trackedSince)
        XCTAssertEqual(removed.periods.first?.end, lastReach,
                       "the last reach is the last instant we can prove anyone was watching")
        XCTAssertFalse(removed.observed(at: Date()), "and nothing since")

        let neverUsed = try XCTUnwrap(targets.first { $0.id == neverUsedId })
        XCTAssertTrue(neverUsed.periods.isEmpty,
                      "an app removed without ever being reached for was never observed")

        // The invariant that justifies keeping both fields (0077).
        for target in targets where !target.periods.isEmpty {
            XCTAssertEqual(target.trackedSince, target.firstObserved,
                           "trackedSince stays equal to the earliest period start")
        }
    }

    // MARK: - V4 → V5 (0090, mirror styles)

    /// The stage that adds `Target.style`. Two things to prove and they pull
    /// in opposite directions: nothing is lost, and nothing is invented.
    ///
    /// There is deliberately no backfill — nil IS the value for every mirror
    /// that existed before styles did — so the assertion that matters is that
    /// a V4 row comes through reading as Standard, which is the behaviour it
    /// already had. A migration that helpfully wrote "screen" into every row
    /// would pass a weaker version of this test and quietly make the store's
    /// meaning depend on when a mirror was created.
    func testV4StoreGainsStylesWithoutTouchingExistingMirrors() throws {
        let url = try makeStoreURL()
        let trackedSince = Date(timeIntervalSince1970: 1_720_000_000)
        var redditId: UUID!

        try autoreleasepool {
            let v4Schema = Schema(versionedSchema: SchemaV4.self)
            let v4 = try ModelContainer(
                for: v4Schema,
                configurations: [ModelConfiguration(schema: v4Schema, url: url)])
            let ctx = ModelContext(v4)

            let reddit = SchemaV4.Target(displayName: "Reddit", urlScheme: "reddit://")
            reddit.trackedSince = trackedSince
            redditId = reddit.id
            ctx.insert(reddit)

            // Insert before wiring, every time — the seeding rule this file
            // documents for the earlier stages.
            let reach = SchemaV4.Reach(at: Date(timeIntervalSince1970: 1_721_000_000),
                                       surface: "appIntent", intercepted: true,
                                       reflection: "bored, waiting for the kettle")
            ctx.insert(reach)
            reach.target = reddit

            let period = SchemaV4.TrackingPeriod(start: trackedSince, end: nil)
            ctx.insert(period)
            period.target = reddit

            try ctx.save()
        }

        let ctx = try openLive(at: url)
        let targets = try ctx.fetch(FetchDescriptor<Target>())
        XCTAssertEqual(targets.count, 1)
        let reddit = try XCTUnwrap(targets.first)

        XCTAssertEqual(reddit.id, redditId, "the UUID Shortcuts pins survives (0065)")
        XCTAssertNil(reddit.style,
                     "nothing is backfilled: nil is the honest value for a mirror written before styles")
        XCTAssertEqual(reddit.mirrorStyle, .screen,
                       "and nil reads as the behaviour that mirror already had")
        XCTAssertEqual(reddit.trackedSince, trackedSince)
        XCTAssertEqual(reddit.reaches.count, 1, "reaches survive the stage")
        XCTAssertEqual(reddit.reaches.first?.reflection, "bored, waiting for the kettle",
                       "and so do the user's words")
        XCTAssertEqual(reddit.periods.count, 1, "0077's windows are untouched by 0090")
    }

    /// A style written after the migration round-trips through the same store.
    func testAStyleSurvivesReopeningTheStore() throws {
        let url = try makeStoreURL()
        try autoreleasepool {
            let ctx = try openLive(at: url)
            let reddit = Target(displayName: "Reddit", urlScheme: "reddit://")
            ctx.insert(reddit)
            reddit.mirrorStyle = .count
            try ctx.save()
        }

        let ctx = try openLive(at: url)
        let reddit = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Target>()).first)
        XCTAssertEqual(reddit.mirrorStyle, .count)
    }

    func testLiveSchemaMeetsCloudKitRequirements() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)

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
        let schema = Schema(versionedSchema: SchemaV6.self)
        let reach = try XCTUnwrap(schema.entities.first { $0.name == "Reach" })
        let reflection = try XCTUnwrap(reach.attributes.first { $0.name == "reflection" })
        XCTAssertTrue(reflection.options.contains(.allowsCloudEncryption),
                      "Reach.reflection must stay cloud-encrypted — see SchemaV3, still true at V5")
    }

    // MARK: - Unknown-era quarantine (0087 device find)

    /// A store no schema in the plan knows (here: a throwaway "Relic" model)
    /// is quarantined BEFORE the first open — the device find behind this:
    /// opening it first poisons CoreData's per-URL metadata cache, so the
    /// old open-then-quarantine-then-retry order failed identically on the
    /// retry and crash-looped launch until the app was deleted.
    func testAnUnknownEraStoreIsQuarantinedUnopenedAndTheLiveStoreCreates() throws {
        let url = try makeStoreURL()
        try autoreleasepool {
            let relicSchema = Schema(versionedSchema: RelicSchema.self)
            let relic = try ModelContainer(
                for: relicSchema,
                configurations: [ModelConfiguration(schema: relicSchema, url: url)])
            let ctx = ModelContext(relic)
            ctx.insert(RelicSchema.Relic(name: "june prototype"))
            try ctx.save()
        }

        AppDatabase.quarantineUnknownEraStore(at: url)

        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: url.path),
                       "the alien store is moved aside, not left to poison the open")
        XCTAssertTrue(fm.fileExists(atPath: url.path + ".broken"),
                      "the bytes survive as .broken for manual recovery")
        let live = try openLive(at: url)
        XCTAssertEqual(try live.fetchCount(FetchDescriptor<Target>()), 0,
                       "a fresh, empty live store stands in its place")
    }

    /// The check must recognize EVERY plan version, not just the live one: a
    /// V1 store is incompatible with V4's model but the plan migrates it, so
    /// quarantining it would destroy exactly what the plan exists to save.
    func testAKnownOldStoreIsNotQuarantined() throws {
        let url = try makeStoreURL()
        try autoreleasepool {
            let v1Schema = Schema(versionedSchema: SchemaV1.self)
            let v1 = try ModelContainer(
                for: v1Schema,
                configurations: [ModelConfiguration(schema: v1Schema, url: url)])
            let ctx = ModelContext(v1)
            ctx.insert(SchemaV1.Target(displayName: "Instagram", urlScheme: "instagram://",
                                       isSensitive: false, isPro: false, sortOrder: 0))
            try ctx.save()
        }

        AppDatabase.quarantineUnknownEraStore(at: url)

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path),
                      "a V1 store is the migration plan's to open, never quarantine's")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path + ".broken"))
    }
}

/// A schema NO version of the app ever had — the stand-in for the pre-V1
/// fossil found on a real device (2026-08-28, an Attempt/ChatMessage-era
/// store that crash-looped launch).
private enum RelicSchema: VersionedSchema {
    static let versionIdentifier = SwiftData.Schema.Version(0, 0, 1)
    static var models: [any PersistentModel.Type] { [Relic.self] }

    @Model
    final class Relic {
        var name: String = ""
        init(name: String) { self.name = name }
    }
}
