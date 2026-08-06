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

/// Frozen copies of the models as they shipped between 0054 and 0061 — the
/// same freezing V1 got when V2 went live. Never instantiated by app code.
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
             isPro: Bool = false, isTracked: Bool = true,
             sortOrder: Int = 0, bundleIdentifier: String? = nil) {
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

        init(host: String, displayName: String,
             matchScope: String = "domain", path: String = "",
             isTracked: Bool = true, sortOrder: Int = 0) {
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

// MARK: - V3 — the 0061 shape (current)

/// The live models. `AppDatabase` builds its container from this version.
/// V2 → V3 is one addition: `Target.catalogKey`, the frozen catalog token that
/// re-keys the Shortcuts contract off database UUIDs (0061). The stage
/// back-fills it from `urlScheme`; grandfathered custom targets stay `nil`.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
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
        [SchemaV1.self, SchemaV2.self, SchemaV3.self]
    }
    static var stages: [MigrationStage] {
        [
            // V1 → V2: removals only — entities and attributes dropped, nothing
            // renamed, nothing retyped, nothing backfilled — lightweight suffices.
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            // V2 → V3: one added optional column, backfilled after the schema
            // change from the registry's frozen keys.
            .custom(fromVersion: SchemaV2.self, toVersion: SchemaV3.self,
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
