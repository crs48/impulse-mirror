import Foundation
import SwiftData

/// Read access to targets from outside the SwiftUI environment — used by the
/// App Intent / EntityQuery (0001) and the deep-link router. Reads the shared
/// `AppDatabase` container.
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

    /// macOS (0034): the activation observer matches by the activated app's
    /// bundle id. Linear over the tracked set — it's tiny, and it dodges
    /// #Predicate's optional-String comparison edge cases.
    func tracked(bundleId: String) -> Target? {
        tracked().first { $0.bundleIdentifier == bundleId }
    }

    /// Match by bundle id over ALL targets, tombstones included (0083 WP2,
    /// kept by WP9): the Mac seam needs the row's id before it can ask
    /// `StudyStore.seamAdmits`, and the seam no longer applies any tracked
    /// check of its own — the study row is the authority — so the lookup must
    /// not embed one either. Prefers a tracked match so the selection is
    /// exactly what `tracked(bundleId:)` produced whenever one exists
    /// (duplicates shouldn't exist — the catalog dedupes by natural key —
    /// but a tie must not change seam behavior).
    func target(bundleId: String) -> Target? {
        tracked(bundleId: bundleId) ?? all().first { $0.bundleIdentifier == bundleId }
    }
}
