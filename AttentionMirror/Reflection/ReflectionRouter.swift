import Foundation
import Observation

/// Drives presentation of the reflection screen from outside the view tree —
/// the App Intents (0001/0024) and the deep-link router call the begin methods,
/// and the root view presents a full-screen cover bound to `pending`.
@MainActor
@Observable
final class ReflectionRouter {
    static let shared = ReflectionRouter()
    private init() {}

    var pending: PendingReflection?

    /// Per-app: the action knew its app.
    func begin(targetId: UUID, startedAt: Date = Date(), surface: String = "appIntent") {
        pending = PendingReflection(kind: .app(targetId), startedAt: startedAt, surface: surface)
    }

    /// All-apps action (0024): one automation for many apps — ask which app was opened,
    /// then reflect for it.
    func beginAskApp(startedAt: Date = Date(), surface: String = "appIntentAllApps") {
        pending = PendingReflection(kind: .askApp, startedAt: startedAt, surface: surface)
    }

    /// Per-app action fired with no App selected (0024): incomplete setup — show how
    /// to fix it (no reflection).
    func beginIncompleteSetup(startedAt: Date = Date(), surface: String = "appIntentIncomplete") {
        pending = PendingReflection(kind: .incompleteSetup, startedAt: startedAt, surface: surface)
    }

    func clear() { pending = nil }
}

struct PendingReflection: Identifiable, Equatable {
    enum Kind: Equatable {
        case app(UUID)         // normal per-app reflection
        case askApp            // all-apps action: ask which app was opened (0024)
        case incompleteSetup   // per-app action with no App selected (0024)
    }

    let id = UUID()
    let kind: Kind
    let startedAt: Date
    let surface: String
}
