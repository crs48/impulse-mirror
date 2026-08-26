import Foundation
import SwiftData

/// The v2 store lineage (0080 finding 1): a FRESH start, not version 5 of the
/// old one. The v1 product's history (`LegacySchemaHistory.swift`) is frozen
/// and dead — no store opens through it; `LegacyCleanup.purgeLegacyLineage`
/// deletes v1-era store files wholesale on the first v2 launch, which is what
/// "no backwards compatibility, no real users" bought. This file is where the
/// discipline restarts:
///
/// **Every future model change needs a new `VersionedSchema` here plus a
/// stage in `StudyMigrationPlan`** — an undeclared change crashes existing
/// stores instead of migrating them. The 0065 sync-readiness rules carry over
/// unchanged (the reset buys freedom from the past, not the future): no
/// `@Attribute(.unique)`, every attribute optional or defaulted, every
/// relationship optional with an inverse, no `.deny`, prose cloud-encrypted.
/// `MigrationTests` asserts the structural ones on every run.
///
/// The store file is `Study.store` (`AppDatabase.storeURL`) — a different
/// name from the legacy `default.store` on purpose, so the two lineages can
/// never be confused for one another on disk and the legacy purge can key on
/// the old file's existence instead of a UserDefaults latch.

// MARK: - V1 — the study-era shape (current, 0080/0082)

/// The live models. `AppDatabase` builds its container from this version.
///
/// What v2 keeps from the old lineage's live shape, unchanged: `Target` (the
/// app-identity layer — UUIDs are forever, Shortcuts pins them), `Reach`,
/// `WebTarget` (parked with the web seam, 0066 — parked is not dead), and
/// `TrackingPeriod` (0077 observation windows; part of `Target`'s live shape).
///
/// What v2 adds:
/// - `Study` — one purchased week of one app; state lives in the row.
/// - `EntrySurvey` / `ClosingSurvey` — the week's bracketing surveys, prose
///   cloud-encrypted.
/// - `Reach.clusterId` — nil until the desk's validated classify answer
///   writes it (0080 finding 2).
enum StudySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    // Unqualified on purpose: these resolve to the top-level live models, and
    // module-qualifying would break the Mac target, which compiles these
    // sources under its own module name (the SchemaV4 precedent).
    static var models: [any PersistentModel.Type] {
        [Target.self, Reach.self, WebTarget.self, TrackingPeriod.self,
         Study.self, EntrySurvey.self, ClosingSurvey.self]
    }
}

// MARK: - The plan

/// One version, no stages — yet. The plan exists from day one so the next
/// model change has somewhere to put its stage, instead of rediscovering the
/// discipline the old lineage learned in 0054.
enum StudyMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [StudySchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
