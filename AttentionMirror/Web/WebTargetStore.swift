import Foundation
import SwiftData

/// Read/write access to web targets from outside the SwiftUI environment —
/// the deep-link router, the capture-inbox ingester, and the rules publisher.
/// Mirrors `TargetStore` (apps). App-only: extensions never touch SwiftData.
@MainActor
final class WebTargetStore {
    static let shared = WebTargetStore()
    private init() {}

    private var ctx: ModelContext { AppDatabase.shared.context }

    func all() -> [WebTarget] {
        let d = FetchDescriptor<WebTarget>(sortBy: [SortDescriptor(\.sortOrder)])
        return (try? ctx.fetch(d)) ?? []
    }

    /// The rules the extension intercepts on — published to the App Group by
    /// `WebRulesPublisher` whenever this set changes.
    func tracked() -> [WebTarget] {
        let d = FetchDescriptor<WebTarget>(
            predicate: #Predicate { $0.isTracked },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        return (try? ctx.fetch(d)) ?? []
    }

    func target(id: UUID) -> WebTarget? {
        var d = FetchDescriptor<WebTarget>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    /// The existing rule for (host, path, scope), if any — capture dedupe.
    func find(host: String, path: String, scope: String) -> WebTarget? {
        let h = WebTarget.normalizeHost(host)
        var d = FetchDescriptor<WebTarget>(
            predicate: #Predicate { $0.host == h && $0.path == path && $0.matchScope == scope }
        )
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }
}
