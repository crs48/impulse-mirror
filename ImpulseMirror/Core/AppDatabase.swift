import Foundation
import SwiftData

/// Single shared SwiftData container so both the SwiftUI app and the
/// App Intent / EntityQuery (0001 interception) read the same store.
@MainActor
final class AppDatabase {
    static let shared = AppDatabase()

    let container: ModelContainer

    /// The v1 product lineage's store file — SwiftData's default URL
    /// (`default.store` in the App Group's Application Support). Dead since
    /// the v2 fresh-lineage reset (0080): nothing opens it, and
    /// `LegacyCleanup.purgeLegacyLineage` deletes it (plus sidecars and any
    /// `*.broken` quarantine set) on the first v2 launch. Its *existence* is
    /// the "this device ran v1" marker that keys the purge — deliberately not
    /// a UserDefaults latch.
    /// (Nonisolated: it's a pure path computation, and `LegacyCleanup`'s
    /// default arguments evaluate outside the main actor.)
    nonisolated static var legacyStoreURL: URL {
        ModelConfiguration(isStoredInMemoryOnly: false).url
    }

    /// The v2 store (0080 finding 1): a NEW file beside the legacy one, not a
    /// migration of it. A distinct name so the two lineages can never be
    /// mistaken for each other on disk.
    nonisolated static var storeURL: URL {
        legacyStoreURL.deletingLastPathComponent().appendingPathComponent("Study.store")
    }

    private init() {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        // No `cloudKitDatabase:` yet, deliberately (0065). The schema is
        // CloudKit-legal (the fresh lineage keeps the discipline — see
        // StudySchemaHistory) so that enabling sync is this one argument
        // plus entitlements — but the container is not created, the
        // entitlement is not requested, and no schema is deployed, because a
        // CloudKit production schema is append-only forever and this model
        // should ship and take feedback before it is frozen.
        let config = ModelConfiguration(schema: schema, url: Self.storeURL)
        // The store lands in the App Group container (CoreData's default
        // directory follows the app-groups entitlement), and a *fresh* group
        // container has no `Library/Application Support` yet. SwiftData does
        // recover — but only after several hundred lines of CoreData stat/statfs
        // errors walking the path to the volume root, which reads like a crash
        // in a first-launch log and buries anything real. Creating the directory
        // first is the whole fix; it is a no-op once it exists.
        try? FileManager.default.createDirectory(
            at: config.url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        do {
            // 0080 — the fresh lineage. The legacy `default.store` is NOT
            // migrated (no users; LegacyCleanup deletes it). Every future
            // model change needs a new version in StudySchemaHistory + a
            // stage in StudyMigrationPlan — the 0054 discipline, restarted.
            container = try ModelContainer(for: schema,
                                           migrationPlan: StudyMigrationPlan.self,
                                           configurations: [config])
        } catch {
            // Last resort only: a store the migration plan cannot open at all
            // (corrupt, or written by an abandoned build). Rather than
            // crash-loop, quarantine it aside and recreate — the data stays on
            // disk as *.broken for manual recovery instead of being destroyed
            // (0054 review, pass 2 residuals). With the plan above this should
            // never fire for a normal upgrade.
            Self.quarantineStore(at: config.url)
            do {
                container = try ModelContainer(for: schema,
                                               migrationPlan: StudyMigrationPlan.self,
                                               configurations: [config])
            } catch {
                fatalError("Failed to create ModelContainer after store reset: \(error)")
            }
        }
    }

    /// Move the SQLite store, its write-ahead sidecars, AND anything a
    /// half-finished staged migration left beside it (temp destination stores)
    /// aside as `*.broken`, so a fresh store can be created while the old bytes
    /// remain recoverable — all-or-nothing deletion was the pass-2 residual
    /// this replaces. Only reached when the store can't be opened at all;
    /// re-quarantining replaces any previous `*.broken` set.
    private static func quarantineStore(at url: URL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let siblings = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for item in siblings where item.lastPathComponent.hasPrefix(name)
            && item.pathExtension != "broken" {
            let dest = item.appendingPathExtension("broken")
            try? fm.removeItem(at: dest)
            try? fm.moveItem(at: item, to: dest)
        }
    }

    var context: ModelContext { container.mainContext }
}
