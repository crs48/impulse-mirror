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

    func target(id: UUID) -> Target? {
        var descriptor = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? ctx.fetch(descriptor).first
    }

    /// Targets eligible for sharing (0007): sensitive ones (0002) are never shareable.
    func shareableTargets() -> [Target] {
        all().filter { !$0.isSensitive }
    }
}
