import Foundation
import Observation

/// Drives presentation of the reflection screen from outside the view tree —
/// the App Intent (0001) and the deep-link router both call `begin(...)`, and
/// the root view presents a full-screen cover bound to `pending`.
@MainActor
@Observable
final class ReflectionRouter {
    static let shared = ReflectionRouter()
    private init() {}

    var pending: PendingReflection?

    func begin(targetId: UUID, startedAt: Date = Date(), surface: String = "appIntent") {
        pending = PendingReflection(targetId: targetId, startedAt: startedAt, surface: surface)
    }

    /// The generic action fired without an app set (0024) — nothing to reflect on,
    /// so the container shows a graceful "not linked yet" hint (never a chooser).
    func beginUnlinked(startedAt: Date = Date(), surface: String = "appIntentUnlinked") {
        pending = PendingReflection(targetId: nil, startedAt: startedAt, surface: surface)
    }

    func clear() { pending = nil }
}

struct PendingReflection: Identifiable, Equatable {
    let id = UUID()
    let targetId: UUID?       // nil = unlinked automation → "not linked yet" hint
    let startedAt: Date
    let surface: String
}
