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

    /// Lookup by the frozen catalog token (0089). Linear like `tracked(bundleId:)`,
    /// for the same reasons: the set is tiny, and it dodges #Predicate's
    /// optional-String comparison edge cases.
    func target(catalogKey: String) -> Target? {
        all().first { $0.catalogKey == catalogKey }
    }

    /// Resolve a Shortcuts wire id — catalog key, or UUID string for pre-0089
    /// bindings and grandfathered customs — to its row's UUID, the identity every
    /// internal seam keys on. Read-only: a key this store has no row for returns
    /// nil (the close intent's case — a close must never mint a target).
    func resolve(entityId: String) -> UUID? {
        if let uuid = UUID(uuidString: entityId) { return target(id: uuid)?.id }
        return target(catalogKey: entityId)?.id
    }

    /// `resolve(entityId:)`, plus the open intent's first-fire creation: for a
    /// known catalog key with no row yet, this is the one write this store makes
    /// (0089) — an automation firing to *open* an app is an unambiguous statement
    /// the user wants it intercepted, so the target is created tracked.
    /// Resolution in `TargetAppQuery` stays read-only; creation happens only
    /// here, on first fire.
    func resolveOrCreate(entityId: String) -> UUID? {
        if let existing = resolve(entityId: entityId) { return existing }
        guard UUID(uuidString: entityId) == nil,
              let entry = SchemeRegistry.entry(forKey: entityId) else { return nil }
        let created = Target(displayName: entry.name,
                             urlScheme: entry.scheme,
                             sfSymbol: entry.symbol,
                             catalogKey: entry.key,
                             sortOrder: all().count)
        ctx.insert(created)
        ctx.saveRecordingFailure()
        return created.id
    }

    /// macOS (0034): the activation observer matches by the activated app's
    /// bundle id. Linear over the tracked set — it's tiny, and it dodges
    /// #Predicate's optional-String comparison edge cases.
    func tracked(bundleId: String) -> Target? {
        tracked().first { $0.bundleIdentifier == bundleId }
    }
}
