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

    /// The automation fired with no App set (incomplete setup, 0024) — the container
    /// shows a picker that explains and lets the user pick the app they opened.
    func beginAppPicker(startedAt: Date = Date(), surface: String = "appIntentNoApp") {
        pending = PendingReflection(targetId: nil, startedAt: startedAt, surface: surface)
    }

    func clear() { pending = nil }
}

struct PendingReflection: Identifiable, Equatable {
    let id = UUID()
    let targetId: UUID?       // nil = no App set (incomplete setup) → the app picker (0024)
    let startedAt: Date
    let surface: String
}
