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

// MARK: - V3 — the CloudKit-legal shape (frozen, 0065)

/// Frozen copies of the models as they shipped for 0065 — the shape a store
/// written by a 0065-era build has on disk. Never instantiated by app code.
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
}

// MARK: - V4 — the 0068 shape (current)

/// The live models. `AppDatabase` builds its container from this version.
/// V3 → V4 is one addition: `Target.catalogKey`, the frozen catalog token
/// (`SchemeRegistry.Entry.key`) that re-keys the Shortcuts contract off
/// database UUIDs (0068). Optional, so it stays CloudKit-legal under 0065's
/// admission rules. The stage back-fills it from `urlScheme`; grandfathered
/// custom targets stay `nil` and keep binding by UUID string.
///
/// The stage is *custom* (it backfills), which is a pre-sync-only luxury —
/// 0065's clause that a synced store permits only lightweight migrations
/// starts binding once a CloudKit container is attached, and sync is not on.
enum SchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    // Unqualified on purpose: these resolve to the top-level live models (no
    // nested siblings exist in this enum), and module-qualifying would break
    // the Mac target, which compiles these sources under its own module name.
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self]
    }
}

// MARK: - The plan

enum MirrorMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self]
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
            // One added optional column, backfilled after the schema change
            // from the registry's frozen keys (0068).
            .custom(fromVersion: SchemaV3.self, toVersion: SchemaV4.self,
                    willMigrate: nil,
                    didMigrate: { context in
                        let targets = try context.fetch(FetchDescriptor<Target>())
                        for target in targets {
                            target.catalogKey = SchemeRegistry.key(forScheme: target.urlScheme)
                        }
                        try context.save()
                    }),
        ]
    }
}
