import CoreData
import Foundation
import SwiftData

/// Single shared SwiftData container so both the SwiftUI app and the
/// App Intent / EntityQuery (0001 interception) read the same store.
@MainActor
final class AppDatabase {
    static let shared = AppDatabase()

    let container: ModelContainer

    private init() {
        let schema = Schema(versionedSchema: SchemaV5.self)
        // No `cloudKitDatabase:` yet, deliberately (0065). The schema is
        // CloudKit-legal as of V3 (and still is at V4) so that enabling sync is
        // this one argument
        // plus entitlements — but the container is not created, the
        // entitlement is not requested, and no schema is deployed, because a
        // CloudKit production schema is append-only forever and this model
        // should ship and take feedback before it is frozen.
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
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
        // BEFORE the first open (0087 device find, 2026-08-28): a store from
        // an era no schema in the plan knows — a pre-V1 fossil, or another
        // writer entirely — must be quarantined UNOPENED. Opening it first
        // and quarantining on failure (the old order) does not work:
        // CoreData caches store metadata per URL inside the process, so the
        // in-place retry below failed identically even after the file was
        // moved aside, and the fatalError crash-looped every launch until
        // the app was deleted. Reading metadata does not open the store, so
        // this check poisons nothing.
        Self.quarantineUnknownEraStore(at: config.url)
        do {
            // 0054 — a real migration plan at last: a pre-0054 (V1) store
            // migrates in place instead of being wiped. Every future model
            // change needs a new version in SchemaHistory + a stage in the
            // plan — see the discipline note there.
            container = try ModelContainer(for: schema,
                                           migrationPlan: MirrorMigrationPlan.self,
                                           configurations: [config])
        } catch {
            // Last resort only: a store the migration plan cannot open at all
            // (predates V1, or is corrupt). Rather than crash-loop, quarantine
            // it aside and recreate — the data stays on disk as *.broken for
            // manual recovery instead of being destroyed (0054 review, pass 2
            // residuals). With the plan above this should never fire for a
            // normal upgrade.
            Self.quarantineStore(at: config.url)
            do {
                container = try ModelContainer(for: schema,
                                               migrationPlan: MirrorMigrationPlan.self,
                                               configurations: [config])
            } catch {
                fatalError("Failed to create ModelContainer after store reset: \(error)")
            }
        }
        // 0091 — re-run the catalog-key reconcile on every container creation.
        // The V4 → V5 stage swallows a failed save (a throw would quarantine
        // the store), so this is the retry that makes that failure heal instead
        // of lasting forever — and it lives HERE, not at a launch site, so
        // every entry point on every platform gets it (the Mac app has its own
        // bootstrap, and a future extension would too). Idempotent: it saves
        // only when it changed something. Uses the local container, not
        // `shared` — `shared` is what is being initialized right now.
        CatalogKeyBackfill.run(in: container.mainContext,
                               failureDetail: "0091 catalog-key heal")
    }

    /// Quarantine a store whose model version matches NO schema the
    /// migration plan knows (checked against every version in
    /// `MirrorMigrationPlan.schemas`, not just the live one — a V1 store is
    /// unknown to V4 but the plan migrates it, so it must stay put). A
    /// missing file, unreadable metadata, or any recognized version is a
    /// no-op. Internal so `MigrationTests` can drive it against a fixture.
    nonisolated static func quarantineUnknownEraStore(at url: URL) {
        guard FileManager.default.fileExists(atPath: url.path),
              let meta = try? NSPersistentStoreCoordinator.metadataForPersistentStore(
                  type: .sqlite, at: url) else { return }
        // Quarantine only on a POSITIVE verdict (0087 review pass 4): "no
        // model could be built" and "every model rejected the store" must
        // not be conflated — if `makeManagedObjectModel` failed across the
        // board (an OS regression, in-process entity-claiming ambiguity),
        // moving a healthy store aside here would reset the user's history,
        // and the NEXT launch's re-quarantine would then overwrite the good
        // `.broken` copy with the fresh empty store. When nothing can be
        // judged, leave the file for the normal open below to decide.
        // Reversed: the live schema is the overwhelmingly common match, so
        // a healthy launch builds ONE model, not one per plan version.
        var anyModelBuilt = false
        for versioned in MirrorMigrationPlan.schemas.reversed() {
            guard let model = NSManagedObjectModel.makeManagedObjectModel(
                for: versioned.models) else { continue }
            anyModelBuilt = true
            if model.isConfiguration(withName: nil, compatibleWithStoreMetadata: meta) {
                return                              // known era: the plan's to open
            }
        }
        if anyModelBuilt { quarantineStore(at: url) }
    }

    /// Move the SQLite store, its write-ahead sidecars, AND anything a
    /// half-finished staged migration left beside it (temp destination stores)
    /// aside as `*.broken`, so a fresh store can be created while the old bytes
    /// remain recoverable — all-or-nothing deletion was the pass-2 residual
    /// this replaces. Only reached when the store can't be opened at all;
    /// re-quarantining replaces any previous `*.broken` set.
    nonisolated private static func quarantineStore(at url: URL) {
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
