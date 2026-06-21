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

    /// Quick-mode (0013): one multi-app automation fired but didn't tell us which
    /// app — the container shows a "which app?" chooser first.
    func beginUnknown(startedAt: Date = Date(), surface: String = "appIntentMulti") {
        pending = PendingReflection(targetId: nil, startedAt: startedAt, surface: surface)
    }

    func clear() { pending = nil }
}

struct PendingReflection: Identifiable, Equatable {
    let id = UUID()
    let targetId: UUID?       // nil = quick-mode, ask which app
    let startedAt: Date
    let surface: String
}
