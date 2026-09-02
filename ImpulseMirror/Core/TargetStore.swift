import Foundation
import SwiftData

/// Target access from outside the SwiftUI environment — used by the App Intent /
/// EntityQuery (0001) and the deep-link router, over the shared `AppDatabase`
/// container. Read-only except `resolveOrCreate(entityId:)`, the 0089
/// first-fire creation path.
@MainActor
final class TargetStore {
    static let shared = TargetStore()
    private init() {}

    private var ctx: ModelContext { AppDatabase.shared.context }

    func all() -> [Target] {
        let descriptor = FetchDescriptor<Target>(sortBy: [SortDescriptor(\.sortOrder)])
        return (try? ctx.fetch(descriptor)) ?? []
    }

    /// The apps the user actively tracks (0016/0031) — drives runtime per-app action
    /// generation (`TargetAppQuery.suggestedEntities`).
    func tracked() -> [Target] {
        var descriptor = FetchDescriptor<Target>(
            predicate: #Predicate { $0.isTracked },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        descriptor.fetchLimit = nil
        return (try? ctx.fetch(descriptor)) ?? []
    }

    func target(id: UUID) -> Target? {
        var descriptor = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }

    /// The one wire-id dispatch (0089): a UUID string is a pre-0089 binding or a
    /// grandfathered custom target, resolved by row id; anything else is a frozen
    /// catalog key. Key lookup prefers a tracked row — a pre-0059 store can hold
    /// two rows with one scheme, so the V4 → V5 backfill's era could leave a
    /// duplicate key, and the binding must land on the live row, not the
    /// tombstone. Every reader of a wire id goes through here (`TargetAppQuery`
    /// included, via `among:` so a batch of identifiers costs one fetch); a
    /// second copy of this branching is how the picker and the intents drift
    /// apart about what a binding names.
    func target(entityId: String, among rows: [Target]? = nil) -> Target? {
        let rows = rows ?? all()
        if let uuid = UUID(uuidString: entityId) { return rows.first { $0.id == uuid } }
        return rows.first { $0.catalogKey == entityId && $0.isTracked }
            ?? rows.first { $0.catalogKey == entityId }
    }

    /// Resolve a Shortcuts wire id to its row's UUID, the identity every
    /// internal seam keys on. Read-only: a key this store has no row for returns
    /// nil (the close intent's case — a close must never mint a target).
    func resolve(entityId: String) -> UUID? {
        target(entityId: entityId)?.id
    }

    /// `resolve(entityId:)`, plus the open intent's first-fire creation: a known
    /// catalog key with no row yet is created — through `MirrorCreation.track`,
    /// the one creation seam (0072), so the first-fire row gets its observation
    /// window (0077), the funnel event, and the same scheme-dedupe as every
    /// other path. An automation firing to *open* an app is an unambiguous
    /// statement the user wants it intercepted, so created means tracked.
    /// Returns `isTracked` beside the id so the intent's 0076 pre-gate needs no
    /// second store read.
    func resolveOrCreate(entityId: String) -> (id: UUID, isTracked: Bool)? {
        if let existing = target(entityId: entityId) {
            return (existing.id, existing.isTracked)
        }
        guard let entry = SchemeRegistry.entry(forKey: entityId) else { return nil }
        let created = MirrorCreation.track(entry, in: ctx)
        return (created.id, created.isTracked)
    }

    /// macOS (0034): the activation observer matches by the activated app's
    /// bundle id. Linear over the tracked set — it's tiny, and it dodges
    /// #Predicate's optional-String comparison edge cases.
    func tracked(bundleId: String) -> Target? {
        tracked().first { $0.bundleIdentifier == bundleId }
    }
}
