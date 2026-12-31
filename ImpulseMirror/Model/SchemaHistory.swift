import Foundation
import SwiftData

/// The store's version history (0054). Until now `AppDatabase` destructively
/// reset on any schema mismatch; from here on, upgrades migrate.
///
/// **The discipline this buys and costs:** every future model change must be a
/// new `VersionedSchema` here plus a stage in `MirrorMigrationPlan` — change a
/// model without one and existing stores crash instead of migrating. The reset
/// in `AppDatabase` remains only as a last resort for a store too broken to
/// open at all.
///
/// V1 → V2 is removals only (the `Open`, `WebVisit`, and `CheckInResponse`
/// models; per-target sensitivity; assorted write-only fields), so the stage
/// is lightweight: no data transformation, and everything that still has a
/// home carries over — targets, reaches, reflections, web targets.
///
/// V2 → V3 (0065) is constraints and metadata only — the schema becomes
/// CloudKit-legal so that syncing is a later configuration change rather than
/// a later schema project. Also lightweight, also lossless. See `SchemaV3`.

// MARK: - V1 — the pre-0054 shape (main, July 2026)

/// Frozen copies of the models as they shipped before 0054. Never instantiated
/// by app code; they exist so SwiftData can read a V1 store and migrate it.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, Open.self,
         CheckInResponse.self, WebTarget.self, WebVisit.self]
    }

    @Model
    final class Target {
        @Attribute(.unique) var id: UUID
        var displayName: String
        var urlScheme: String
        var sfSymbol: String
        var isSensitive: Bool
        var isPro: Bool
        var isTracked: Bool = true
        var sortOrder: Int
        var createdAt: Date
        var bundleIdentifier: String?
        @Relationship(deleteRule: .cascade, inverse: \Reach.target)
        var reaches: [Reach] = []

        init(displayName: String, urlScheme: String, sfSymbol: String = "app.dashed",
             isSensitive: Bool = false, isPro: Bool = false, isTracked: Bool = true,
             sortOrder: Int = 0, bundleIdentifier: String? = nil) {
            self.id = UUID()
            self.displayName = displayName
            self.urlScheme = urlScheme
            self.sfSymbol = sfSymbol
            self.isSensitive = isSensitive
            self.isPro = isPro
            self.isTracked = isTracked
            self.sortOrder = sortOrder
            self.createdAt = Date()
            self.bundleIdentifier = bundleIdentifier
        }
    }

    @Model
    final class Reach {
        @Attribute(.unique) var id: UUID
        var target: Target?
        var webTarget: WebTarget?
        var at: Date
        var surface: String
        var intercepted: Bool
        var reflection: String?
        var inputMethod: String?
        var isSensitive: Bool
        @Relationship(deleteRule: .cascade, inverse: \Open.reach)
        var opens: [Open] = []

        init(target: Target? = nil, webTarget: WebTarget? = nil, at: Date,
             surface: String = "appIntent", intercepted: Bool,
             reflection: String? = nil, inputMethod: String? = nil,
             isSensitive: Bool = false) {
            self.id = UUID()
            self.target = target
            self.webTarget = webTarget
            self.at = at
            self.surface = surface
            self.intercepted = intercepted
            self.reflection = reflection
            self.inputMethod = inputMethod
            self.isSensitive = isSensitive
            self.opens = []
        }
    }

    @Model
    final class Open {
        @Attribute(.unique) var id: UUID
        var at: Date
        var reach: Reach?

        init(at: Date) {
            self.id = UUID()
            self.at = at
        }
    }

    @Model
    final class CheckInResponse {
        @Attribute(.unique) var id: UUID
        var itemId: String
        var packId: String
        var value: String?
        var status: String
        var createdAt: Date

        init(itemId: String, packId: String, value: String?, status: String) {
            self.id = UUID()
            self.itemId = itemId
            self.packId = packId
            self.value = value
            self.status = status
            self.createdAt = Date()
        }
    }

    @Model
    final class WebTarget {
        @Attribute(.unique) var id: UUID
        var host: String
        var displayName: String
        var isSensitive: Bool
        var createdAt: Date
        var matchScope: String = "domain"
        var path: String = ""
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Relationship(deleteRule: .cascade, inverse: \WebVisit.webTarget)
        var visits: [WebVisit] = []

        init(host: String, displayName: String, isSensitive: Bool = false,
             matchScope: String = "domain", path: String = "",
             isTracked: Bool = true, sortOrder: Int = 0) {
            self.id = UUID()
            self.host = host
            self.displayName = displayName
            self.isSensitive = isSensitive
            self.createdAt = Date()
            self.matchScope = matchScope
            self.path = path
            self.isTracked = isTracked
            self.sortOrder = sortOrder
        }
    }

    @Model
    final class WebVisit {
        @Attribute(.unique) var id: UUID
        var webTarget: WebTarget?
        var startedAt: Date
        var seconds: Double
        var sliceCount: Int
        var endedReason: String

        init(webTarget: WebTarget?, startedAt: Date, seconds: Double,
             sliceCount: Int, endedReason: String) {
            self.id = UUID()
            self.webTarget = webTarget
            self.startedAt = startedAt
            self.seconds = seconds
            self.sliceCount = sliceCount
            self.endedReason = endedReason
        }
    }
}

// MARK: - V2 — the 0054 shape (frozen)

/// Frozen copies of the models as they shipped for 0054 — the shape a store
/// written by any build between 0054 and 0065 has on disk. Like `SchemaV1`,
/// these are never instantiated by app code; they exist so SwiftData can read
/// a V2 store and migrate it forward.
///
/// These were the *live* models until 0065 made the live shape CloudKit-legal;
/// freezing them here is the 0054 discipline working as designed.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self]
    }

    @Model
    final class Target {
        @Attribute(.unique) var id: UUID
        var displayName: String
        var urlScheme: String
        var sfSymbol: String
        var isPro: Bool
        var isTracked: Bool = true
        var sortOrder: Int
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var bundleIdentifier: String?
        @Relationship(deleteRule: .cascade, inverse: \Reach.target)
        var reaches: [Reach] = []

        init(displayName: String, urlScheme: String, sfSymbol: String = "app.dashed",
             isPro: Bool = false, isTracked: Bool = true, sortOrder: Int = 0,
             bundleIdentifier: String? = nil) {
            self.id = UUID()
            self.displayName = displayName
            self.urlScheme = urlScheme
            self.sfSymbol = sfSymbol
            self.isPro = isPro
            self.isTracked = isTracked
            self.sortOrder = sortOrder
            self.trackedSince = Date()
            self.bundleIdentifier = bundleIdentifier
        }
    }

    @Model
    final class Reach {
        @Attribute(.unique) var id: UUID
        var target: Target?
        var webTarget: WebTarget?
        var at: Date
        var surface: String
        var intercepted: Bool
        var reflection: String?
        var inputMethod: String?

        init(target: Target? = nil, webTarget: WebTarget? = nil, at: Date,
             surface: String = "appIntent", intercepted: Bool,
             reflection: String? = nil, inputMethod: String? = nil) {
            self.id = UUID()
            self.target = target
            self.webTarget = webTarget
            self.at = at
            self.surface = surface
            self.intercepted = intercepted
            self.reflection = reflection
            self.inputMethod = inputMethod
        }
    }

    @Model
    final class WebTarget {
        @Attribute(.unique) var id: UUID
        var host: String
        var displayName: String
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var matchScope: String = "domain"
        var path: String = ""
        var isTracked: Bool = true
        var sortOrder: Int = 0

        init(host: String, displayName: String, matchScope: String = "domain",
             path: String = "", isTracked: Bool = true, sortOrder: Int = 0) {
            self.id = UUID()
            self.host = host
            self.displayName = displayName
            self.trackedSince = Date()
            self.matchScope = matchScope
            self.path = path
            self.isTracked = isTracked
            self.sortOrder = sortOrder
        }
    }
}

// MARK: - V3 — the CloudKit-legal shape (current, 0065)

/// The live models. `AppDatabase` builds its container from this version.
///
/// **Nothing about V3 changes what the app stores or how it behaves.** Every
/// difference is a CloudKit admission requirement, paid now — while the
/// installed base is small and the migration chain is short — so that turning
/// sync on later is a configuration change rather than a schema project
/// (0065). The four differences from V2:
///
/// 1. **No `@Attribute(.unique)`.** CloudKit cannot enforce cross-device
///    uniqueness, and a container built from a schema that asks for it refuses
///    to open. Nothing is lost: `id` is minted by `init` and never reused, so
///    the constraint could not fire, and the three catalog insert sites
///    (`WebIngest`, `TrackedSitesView`, `TrackedAppsView`) already dedupe by
///    natural key in app code — which is also the dedup key a future sync pass
///    would use.
/// 2. **Every attribute optional or defaulted.** Same rule, same enforcement.
///    The defaults are for the *schema*; `init` still sets every one of them,
///    so no caller sees a difference and no row is ever written with a
///    placeholder.
/// 3. **`WebTarget.reaches`, the missing inverse.** `Reach.webTarget` was a
///    one-way relationship; CloudKit requires every relationship to have an
///    inverse. Declaring it is behaviourally inert here — nothing in the app
///    hard-deletes a target (untracking is a soft flag, precisely so history
///    survives), so the cascade rule has no live path to fire on. It mirrors
///    `Target.reaches` exactly.
/// 4. **`Reach.reflection` is cloud-encrypted.** The user's own words are the
///    one field that must never be readable in iCloud. Folded in now rather
///    than at sync time because encryption status is part of the CloudKit
///    schema, and a field deployed plain to production can never be flipped to
///    encrypted afterwards. It affects only a future iCloud copy — local
///    storage is unchanged.
///
/// The discipline note in the header applies with a new clause: once sync is
/// on, only *lightweight* migrations remain possible, and CloudKit's deployed
/// schema is append-only — no deletes, no renames, no retypes. A future
/// re-think as aggressive as 0054's purge is a pre-sync-only luxury.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self]
    }

    // Frozen by 0077, exactly as V2 was frozen by 0065. These were the live
    // models until `TrackingPeriod` arrived; a `Target` here has no `periods`,
    // which is the whole difference between this version and V4.

    @Model
    final class Target {
        var id: UUID = UUID()
        var displayName: String = ""
        var urlScheme: String = ""
        var sfSymbol: String = "app.dashed"
        var isPro: Bool = false
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var bundleIdentifier: String?
        @Relationship(deleteRule: .cascade, inverse: \Reach.target)
        var reaches: [Reach] = []

        init(displayName: String, urlScheme: String, sfSymbol: String = "app.dashed",
             isPro: Bool = false, isTracked: Bool = true, sortOrder: Int = 0,
             bundleIdentifier: String? = nil) {
            self.id = UUID()
            self.displayName = displayName
            self.urlScheme = urlScheme
            self.sfSymbol = sfSymbol
            self.isPro = isPro
            self.isTracked = isTracked
            self.sortOrder = sortOrder
            self.trackedSince = Date()
            self.bundleIdentifier = bundleIdentifier
        }
    }

    @Model
    final class Reach {
        var id: UUID = UUID()
        var target: Target?
        var webTarget: WebTarget?
        var at: Date = Date()
        var surface: String = "appIntent"
        var intercepted: Bool = true
        @Attribute(.allowsCloudEncryption) var reflection: String?
        var inputMethod: String?

        init(target: Target? = nil, webTarget: WebTarget? = nil, at: Date = Date(),
             surface: String = "appIntent", intercepted: Bool = true,
             reflection: String? = nil, inputMethod: String? = nil) {
            self.id = UUID()
            self.target = target
            self.webTarget = webTarget
            self.at = at
            self.surface = surface
            self.intercepted = intercepted
            self.reflection = reflection
            self.inputMethod = inputMethod
        }
    }

    @Model
    final class WebTarget {
        var id: UUID = UUID()
        var host: String = ""
        var displayName: String = ""
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var matchScope: String = "domain"
        var path: String = ""
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Relationship(deleteRule: .cascade, inverse: \Reach.webTarget)
        var reaches: [Reach] = []

        init(host: String, displayName: String, matchScope: String = "domain",
             path: String = "", isTracked: Bool = true, sortOrder: Int = 0) {
            self.id = UUID()
            self.host = host
            self.displayName = displayName
            self.trackedSince = Date()
            self.matchScope = matchScope
            self.path = path
            self.isTracked = isTracked
            self.sortOrder = sortOrder
        }
    }
}

// MARK: - V4 — observation windows (frozen by 0090)

/// The 0077 shape: the first version with `TrackingPeriod`, and the last
/// without `Target.style`. Frozen by 0090 exactly as V3 was frozen by 0077 —
/// these are never instantiated by app code, they exist so SwiftData can read
/// a V4 store and migrate it forward.
///
/// One addition: `TrackingPeriod`, and the `Target.periods` relationship that
/// owns it. Nothing else moves — no attribute is renamed, retyped or dropped.
///
/// **Why the store had to grow for this.** Until now the only temporal fact
/// about tracking was `Target.trackedSince`, a single date that survives
/// untrack and re-track. So a zero on the mirror's bars meant either "you did
/// not reach for it" or "the mirror was removed that week", with nothing in
/// the store able to tell them apart, and every trend built on top inherited
/// the ambiguity. Periods record when we were actually watching.
///
/// **The version number was a coordination call** (Ananta, Aug 2026): a
/// `SchemaV4` also exists on the catalog-key re-key branch, and that one gets
/// renumbered when it lands. Nothing in Swift or the tests catches two
/// `VersionedSchema`s claiming one version — it surfaces when a real store
/// tries to migrate, which is the worst place to find out.
///
/// Sync rules (0065) hold: no `.unique`, every attribute optional or
/// defaulted, the relationship optional with a declared inverse, cascade
/// rather than `.deny`.
enum SchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    // Unqualified on purpose: inside this enum these resolve to the NESTED
    // frozen copies below, not the live models. Module-qualifying would break
    // the Mac target, which compiles these sources under its own module name.
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self, TrackingPeriod.self]
    }

    @Model
    final class Target {
        var id: UUID = UUID()
        var displayName: String = ""
        var urlScheme: String = ""
        var sfSymbol: String = "app.dashed"
        var isPro: Bool = false
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var bundleIdentifier: String?
        @Relationship(deleteRule: .cascade, inverse: \Reach.target)
        var reaches: [Reach] = []
        @Relationship(deleteRule: .cascade, inverse: \TrackingPeriod.target)
        var periods: [TrackingPeriod] = []

        init(displayName: String, urlScheme: String, sfSymbol: String = "app.dashed",
             isPro: Bool = false, isTracked: Bool = true, sortOrder: Int = 0,
             bundleIdentifier: String? = nil) {
            self.id = UUID()
            self.displayName = displayName
            self.urlScheme = urlScheme
            self.sfSymbol = sfSymbol
            self.isPro = isPro
            self.isTracked = isTracked
            self.sortOrder = sortOrder
            self.trackedSince = Date()
            self.bundleIdentifier = bundleIdentifier
        }
    }

    @Model
    final class Reach {
        var id: UUID = UUID()
        var target: Target?
        var webTarget: WebTarget?
        var at: Date = Date()
        var surface: String = "appIntent"
        var intercepted: Bool = true
        @Attribute(.allowsCloudEncryption) var reflection: String?
        var inputMethod: String?

        init(target: Target? = nil, webTarget: WebTarget? = nil, at: Date = Date(),
             surface: String = "appIntent", intercepted: Bool = true,
             reflection: String? = nil, inputMethod: String? = nil) {
            self.id = UUID()
            self.target = target
            self.webTarget = webTarget
            self.at = at
            self.surface = surface
            self.intercepted = intercepted
            self.reflection = reflection
            self.inputMethod = inputMethod
        }
    }

    @Model
    final class WebTarget {
        var id: UUID = UUID()
        var host: String = ""
        var displayName: String = ""
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var matchScope: String = "domain"
        var path: String = ""
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Relationship(deleteRule: .cascade, inverse: \Reach.webTarget)
        var reaches: [Reach] = []

        init(host: String, displayName: String, matchScope: String = "domain",
             path: String = "", isTracked: Bool = true, sortOrder: Int = 0) {
            self.id = UUID()
            self.host = host
            self.displayName = displayName
            self.trackedSince = Date()
            self.matchScope = matchScope
            self.path = path
            self.isTracked = isTracked
            self.sortOrder = sortOrder
        }
    }

    @Model
    final class TrackingPeriod {
        var id: UUID = UUID()
        var start: Date = Date()
        var end: Date?
        var target: Target?

        init(start: Date = Date(), end: Date? = nil, target: Target? = nil) {
            self.id = UUID()
            self.start = start
            self.end = end
            self.target = target
        }
    }
}

// MARK: - V5 — mirror styles (frozen by 0091, 0090)

/// Frozen copies of the models as they shipped for 0090 — the shape a store
/// written by a 0090-era build has on disk. Never instantiated by app code.
///
/// One addition over V4: `Target.style`, the raw value of a `MirrorStyle`. Optional,
/// with **nil reading as `.screen`** in `Target.mirrorStyle`, so no row needs
/// backfilling and every mirror written before this feature keeps the shipped
/// behaviour. Nothing else moves — no attribute is renamed, retyped or
/// dropped, and no entity is added — which is what makes the stage
/// lightweight (the V1→V2 precedent, not V3→V4's).
///
/// **The version number resolved as ruled** (Ananta, 2026-09-07): the
/// catalog-key re-key branch landed second and renumbered to `SchemaV6`
/// (0091). Nothing in Swift or the tests catches two `VersionedSchema`s
/// claiming one version — it surfaces when a real store tries to migrate,
/// which is the worst place to find out. Third occurrence of the hazard;
/// the V4 comment recorded the first.
///
/// Sync rules (0065) hold: the new attribute is optional, carries no
/// uniqueness constraint, and needs no inverse.
enum SchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self, TrackingPeriod.self]
    }

    @Model
    final class Target {
        var id: UUID = UUID()
        var displayName: String = ""
        var urlScheme: String = ""
        var sfSymbol: String = "app.dashed"
        var isPro: Bool = false
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var bundleIdentifier: String?
        var style: String?
        @Relationship(deleteRule: .cascade, inverse: \Reach.target)
        var reaches: [Reach] = []
        @Relationship(deleteRule: .cascade, inverse: \TrackingPeriod.target)
        var periods: [TrackingPeriod] = []

        init(displayName: String, urlScheme: String, sfSymbol: String = "app.dashed",
             isPro: Bool = false, isTracked: Bool = true, sortOrder: Int = 0,
             bundleIdentifier: String? = nil, style: String? = nil) {
            self.id = UUID()
            self.displayName = displayName
            self.urlScheme = urlScheme
            self.sfSymbol = sfSymbol
            self.isPro = isPro
            self.isTracked = isTracked
            self.sortOrder = sortOrder
            self.trackedSince = Date()
            self.bundleIdentifier = bundleIdentifier
            self.style = style
        }
    }

    @Model
    final class Reach {
        var id: UUID = UUID()
        var target: Target?
        var webTarget: WebTarget?
        var at: Date = Date()
        var surface: String = "appIntent"
        var intercepted: Bool = true
        @Attribute(.allowsCloudEncryption) var reflection: String?
        var inputMethod: String?

        init(target: Target? = nil, webTarget: WebTarget? = nil, at: Date,
             surface: String = "appIntent", intercepted: Bool,
             reflection: String? = nil, inputMethod: String? = nil) {
            self.id = UUID()
            self.target = target
            self.webTarget = webTarget
            self.at = at
            self.surface = surface
            self.intercepted = intercepted
            self.reflection = reflection
            self.inputMethod = inputMethod
        }
    }

    @Model
    final class WebTarget {
        var id: UUID = UUID()
        var host: String = ""
        var displayName: String = ""
        @Attribute(originalName: "createdAt") var trackedSince: Date = Date()
        var matchScope: String = "domain"
        var path: String = ""
        var isTracked: Bool = true
        var sortOrder: Int = 0
        @Relationship(deleteRule: .cascade, inverse: \Reach.webTarget)
        var reaches: [Reach] = []

        init(host: String, displayName: String, matchScope: String = "domain",
             path: String = "", isTracked: Bool = true, sortOrder: Int = 0) {
            self.id = UUID()
            self.host = host
            self.displayName = displayName
            self.trackedSince = Date()
            self.matchScope = matchScope
            self.path = path
            self.isTracked = isTracked
            self.sortOrder = sortOrder
        }
    }

    @Model
    final class TrackingPeriod {
        var id: UUID = UUID()
        var start: Date = Date()
        var end: Date?
        var target: Target?

        init(start: Date = Date(), end: Date? = nil, target: Target? = nil) {
            self.id = UUID()
            self.start = start
            self.end = end
            self.target = target
        }
    }
}

// MARK: - V6 — the 0091 shape (current)

/// The live models. `AppDatabase` builds its container from this version.
/// V5 → V6 is one addition: `Target.catalogKey`, the frozen catalog token
/// (`SchemeRegistry.Entry.key`) that re-keys the Shortcuts contract off
/// database UUIDs (0091). Optional, so it stays CloudKit-legal under 0065's
/// admission rules. The stage runs the `CatalogKeyBackfill` reconcile;
/// grandfathered custom targets stay `nil` and keep binding by UUID string.
enum SchemaV6: VersionedSchema {
    static let versionIdentifier = Schema.Version(6, 0, 0)
    // Unqualified on purpose: these resolve to the top-level live models, and
    // module-qualifying would break the Mac target, which compiles these
    // sources under its own module name.
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self, TrackingPeriod.self]
    }
}

// MARK: - The plan

enum MirrorMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self,
         SchemaV6.self]
    }
    static var stages: [MigrationStage] {
        [
            // Removals only — entities and attributes dropped, nothing renamed,
            // nothing retyped, nothing backfilled — so lightweight is sufficient.
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            // Constraint and metadata changes only: a dropped uniqueness
            // constraint, schema-level defaults on attributes every row already
            // has a value for, one newly-declared inverse over a foreign key
            // that already exists, and an encryption flag that means nothing
            // until a CloudKit container is attached. No data moves.
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            // 0077 — the first stage that has to BACKFILL. A new entity alone
            // would be lightweight, but an existing store carries targets whose
            // observation history has to be reconstructed, and a store that
            // migrates to V4 with no periods reads as "never observed" for
            // every app the user has — which would make their existing reaches
            // impossible, since a reach is itself proof that we were watching.
            .custom(fromVersion: SchemaV3.self, toVersion: SchemaV4.self,
                    willMigrate: nil, didMigrate: backfillObservationWindows),
            // 0090 — one new optional attribute (`Target.style`) and nothing
            // else. There is deliberately no backfill: nil IS the value for
            // every existing mirror, and `Target.mirrorStyle` reads it as
            // `.screen`, which is the behaviour those mirrors already had.
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            // 0091 — one added optional column, reconciled after the schema
            // change from the registry's frozen keys.
            .custom(fromVersion: SchemaV5.self, toVersion: SchemaV6.self,
                    willMigrate: nil, didMigrate: backfillCatalogKeys),
        ]
    }

    /// The V5 → V6 stamp. `AppDatabase` re-runs the same reconcile after every
    /// container creation — the retry that keeps a swallowed save failure here
    /// from being permanent (this stage runs once; without the retry, a
    /// disk-full during migration would leave every catalog row keyless
    /// forever, silently reverting all new bindings to UUID strings).
    ///
    /// Non-throwing for the same reason as `backfillObservationWindows`: a
    /// throw here reads as "store cannot be opened" and costs the user their
    /// visible history, to protect a column that resolution can live without
    /// (an unkeyed catalog target still binds by UUID string).
    @Sendable
    private static func backfillCatalogKeys(_ ctx: ModelContext) {
        CatalogKeyBackfill.run(in: ctx, failureDetail: "0091 catalog-key backfill")
    }

    /// Reconstruct observation windows for a store that predates them (0077).
    ///
    /// Reaches are their own evidence: any instant with a reach was, by
    /// construction, observed. That is what makes this a reconstruction rather
    /// than a guess, and it decides each of the three cases:
    ///
    /// - **Tracked target** → one OPEN period from `trackedSince`. This is the
    ///   one place the backfill can overstate: `trackedSince` survives
    ///   untrack/re-track, so if this user removed and re-added an app before
    ///   V4 existed, the gap is not in the store to be found and the period
    ///   claims coverage across it. There is no honest alternative for history
    ///   we never kept, and it is stated here rather than left for a future
    ///   reader to trust.
    /// - **Untracked target with reaches** → one CLOSED period, ending at the
    ///   last reach: the final instant we can *prove* anyone was watching.
    ///   Understates rather than overstates, which is the right direction.
    /// - **Untracked target with no reaches** → nothing. We genuinely never
    ///   observed anything, and an empty window says that precisely.
    ///
    /// **This function must never throw, and is written not to.** A throw here
    /// propagates out of `ModelContainer(_:migrationPlan:configurations:)`, and
    /// `AppDatabase`'s catch treats that as a store it cannot open: it
    /// quarantines the file aside as `*.broken` and creates an empty one. The
    /// rows survive on disk, but the user opens the app to no mirrors and no
    /// reflections, which is indistinguishable from having lost everything.
    ///
    /// The trade is not close. Every row this backfills is a *statistic* —
    /// worst case some coverage is unknown and a trend caption stays silent.
    /// Rethrowing would risk the user's whole history to protect the accuracy
    /// of a bar chart. So the failure is recorded and swallowed, and the
    /// signature is non-throwing so that a future edit cannot reintroduce the
    /// hazard by adding a `try`.
    @Sendable
    private static func backfillObservationWindows(_ ctx: ModelContext) {
        do {
            // The V4 types, explicitly (0090). This stage runs with the store
            // AT V4, so the context hands back `SchemaV4.Target` rows —
            // fetching the live `Target` here traps with "failed to cast
            // model", which is what freezing V4 turned this line into. It
            // read as the live model only for as long as V4 *was* the live
            // model. Every future stage's didMigrate has the same rule:
            // name the version you are migrating INTO, never the live types.
            let targets = try ctx.fetch(FetchDescriptor<SchemaV4.Target>())
            for target in targets {
                if target.isTracked {
                    ctx.insert(SchemaV4.TrackingPeriod(start: target.trackedSince, target: target))
                } else if let last = target.reaches.map(\.at).max() {
                    ctx.insert(SchemaV4.TrackingPeriod(start: target.trackedSince,
                                                       end: last, target: target))
                }
            }
            try ctx.save()
        } catch {
            // Hopped rather than awaited: `FailureLog` is main-actor isolated
            // and this runs inside container creation, which is already on
            // main. Blocking on it there is how a migration deadlocks.
            Task { @MainActor in
                FailureLog.shared.record(.dataSaveThrew, detail: "0077 window backfill")
            }
        }
    }
}

// MARK: - The catalog-key reconcile (0091)

/// Reconciles `Target.catalogKey` against the registry by stored scheme — the
/// one field old rows carry verbatim. Grandfathered customs match nothing and
/// stay keyless, and so do mirrors a person named themself, whose scheme is
/// empty (0094). The reconcile enforces **exactly one row per key**:
///
/// - The winner is the tracked row; among equals, a row already carrying the
///   key wins, so re-running never migrates a key between rows (no flapping),
///   and among *those* the lowest sortOrder wins.
/// - Every other row carrying that key is CLEARED — a store stamped by an
///   earlier both-rows build, or a revive that stamped a second carrier, is
///   repaired rather than papered over. A duplicate key on the untracked
///   tombstone would otherwise resolve bindings to a row that never held the
///   history (the pre-0059 custom-app form's bare inserts are how one store
///   holds two rows with one scheme).
/// - A key no current scheme derives (a registry scheme corrected after rows
///   were stamped) is left alone: the frozen key IS the binding's identity,
///   and clearing it for scheme drift would break exactly what it protects.
///
/// Called from the V5 → V6 migration stage (once, per store) and from
/// `AppDatabase` after every container creation — the idempotent retry that
/// keeps the stage's swallowed save failure from being permanent, on every
/// platform and entry point. Saves only when it changed something, so it
/// never commits someone else's pending work on a shared context.
///
/// Non-throwing (the migration-stage rationale in `backfillCatalogKeys`);
/// failure stays a `FailureLog` row and the next run retries.
enum CatalogKeyBackfill {
    static func run(in ctx: ModelContext, failureDetail: String) {
        do {
            let targets = try ctx.fetch(
                FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)]))
            var winners: [String: Target] = [:]
            for target in targets {
                guard let key = SchemeRegistry.key(forScheme: target.urlScheme) else { continue }
                func rank(_ t: Target) -> Int {
                    (t.isTracked ? 2 : 0) + (t.catalogKey == key ? 1 : 0)
                }
                if let current = winners[key], rank(target) <= rank(current) { continue }
                winners[key] = target
            }
            var changed = 0
            for (key, winner) in winners {
                for loser in targets where loser !== winner && loser.catalogKey == key {
                    loser.catalogKey = nil
                    changed += 1
                }
                if winner.catalogKey != key {
                    winner.catalogKey = key
                    changed += 1
                }
            }
            if changed > 0 { try ctx.save() }
        } catch {
            // Hopped rather than awaited — this can run inside container
            // creation, already on main; blocking there deadlocks a migration.
            Task { @MainActor in
                FailureLog.shared.record(.dataSaveThrew, detail: failureDetail)
            }
        }
    }
}
