import Foundation
import SwiftData

/// Target access from outside the SwiftUI environment — used by the App Intent /
/// EntityQuery (0001) and the deep-link router, over the shared `AppDatabase`
/// container. Read-only except `resolveOrCreate(entityId:)`, the 0091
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

    /// The one wire-id dispatch (0091): a UUID string is a pre-0091 binding, a
    /// grandfathered custom target or a mirror a person named themself (0094),
    /// resolved by row id; anything else is a frozen catalog key. Key lookup
    /// prefers a tracked row: `CatalogKeyBackfill` reconciles duplicates at
    /// every container creation, but a store can carry two rows with one key
    /// *between* reconciles — a revive through `MirrorCreation.track` stamps
    /// its row immediately, and a store migrated before the reconcile existed
    /// keeps its duplicates until the next launch — so the preference here is
    /// the read-time half of the same invariant, not dead belt-and-braces.
    /// Every reader of a wire id goes through here
    /// (`TargetAppQuery` included, via `among:` so a batch of identifiers costs
    /// one fetch); a second copy of this branching is how the picker and the
    /// intents drift apart about what a binding names.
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
    /// catalog key with no row for ANY spelling of this app is created — through
    /// `MirrorCreation.track`, the one creation seam (0072), so the first-fire
    /// row gets its observation window (0077) like every other path. Returns
    /// `isTracked` beside the id so the intent's 0076 pre-gate needs no second
    /// store read.
    ///
    /// The scheme fallback between the two is load-bearing (0076): on a store
    /// whose key stamp was swallowed and not yet reconciled, this app's row
    /// exists but carries no key. That row must RESOLVE — stamped, tracked or
    /// tombstone as it stands — never fall into creation, where `track`'s
    /// scheme-dedupe would flip a removed mirror back on. Removed stays
    /// removed; the pre-gate reads the returned `isTracked` and stays silent.
    func resolveOrCreate(entityId: String) -> (id: UUID, isTracked: Bool)? {
        let rows = all()
        if let existing = target(entityId: entityId, among: rows) {
            return (existing.id, existing.isTracked)
        }
        guard let entry = SchemeRegistry.entry(forKey: entityId) else { return nil }
        let scheme = SchemeRegistry.normalize(entry.scheme)
        // An empty scheme is nobody's (0094): matching on one would stamp this
        // app's key onto whichever mirror a person named first.
        let named = scheme.isEmpty ? [] : rows.filter { $0.urlScheme == scheme }
        if let existing = named.first(where: \.isTracked) ?? named.first {
            // Stamping is safe here: no row carries this key, or the dispatch
            // above would have matched it.
            existing.catalogKey = entry.key
            ctx.saveRecordingFailure()
            return (existing.id, existing.isTracked)
        }
        // No first-fire funnel event: a background intent can outrun analytics
        // initialization, and the onboarding funnel's conversion is the picker,
        // not an automation (MirrorCreation's "one emitter" story holds).
        let created = MirrorCreation.track(entry, in: ctx, sendingFunnelEvent: false)
        return (created.id, created.isTracked)
    }

    /// macOS (0034): the activation observer matches by the activated app's
    /// bundle id. Linear over the tracked set — it's tiny, and it dodges
    /// #Predicate's optional-String comparison edge cases.
    func tracked(bundleId: String) -> Target? {
        tracked().first { $0.bundleIdentifier == bundleId }
    }
}
