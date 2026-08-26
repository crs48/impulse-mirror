import Foundation
import Observation

/// Drives navigation to a specific app's mirror from outside the view tree (0037).
/// The quick reflection's "See your … mirror" sets `pendingTargetId`, then
/// dismisses. Since the study-only home (0083 WP9) the dashboard IS the
/// mirror: `HomeView` observes this, clears the request, and refreshes —
/// landing on the numbers the reflection just changed.
@MainActor
@Observable
final class MirrorRouter {
    static let shared = MirrorRouter()
    private init() {}

    var pendingTargetId: UUID?

    func show(_ targetId: UUID) { pendingTargetId = targetId }
    func clear() { pendingTargetId = nil }
}
