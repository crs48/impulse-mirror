import Foundation
import Observation

/// Drives navigation to a specific app's mirror from outside the view tree (0037).
/// The quick reflection's "see your mirror instead" sets `pendingTargetId`, then
/// dismisses; the home screen (`TargetsListView`) observes it and pushes that
/// target's `MirrorView` onto its navigation stack.
@MainActor
@Observable
final class MirrorRouter {
    static let shared = MirrorRouter()
    private init() {}

    var pendingTargetId: UUID?

    func show(_ targetId: UUID) { pendingTargetId = targetId }
    func clear() { pendingTargetId = nil }
}
