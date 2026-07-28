import Foundation
import Observation

/// Drives presentation of the reflection screen from outside the view tree —
/// the App Intents (0001/0031) and the deep-link router call the begin methods,
/// and the root view presents a full-screen cover bound to `pending`.
@MainActor
@Observable
final class ReflectionRouter {
    static let shared = ReflectionRouter()
    private init() {}

    var pending: PendingReflection?

    /// Per-app: the action knew its app.
    func begin(targetId: UUID, startedAt: Date = Date(), surface: String = Surface.appIntent.rawValue) {
        pending = PendingReflection(kind: .app(targetId), startedAt: startedAt, surface: surface)
    }

    /// All-apps action (0031): one automation for many apps — ask which app was opened,
    /// then reflect for it.
    func beginAskApp(startedAt: Date = Date(), surface: String = Surface.appIntentAllApps.rawValue) {
        pending = PendingReflection(kind: .askApp, startedAt: startedAt, surface: surface)
    }

    /// Per-app action fired with no App selected (0031): incomplete setup — show how
    /// to fix it (no reflection).
    func beginIncompleteSetup(startedAt: Date = Date(), surface: String = "appIntentIncomplete") {
        pending = PendingReflection(kind: .incompleteSetup, startedAt: startedAt, surface: surface)
    }

    /// Web target (0033): the user tapped "Reflect in Attention Mirror" on the
    /// Safari interstitial. `returnURL` is the page they were opening, so
    /// "continue" can hand them back to Safari exactly where they left.
    func beginWeb(targetId: UUID, returnURL: URL? = nil,
                  startedAt: Date = Date(), surface: String = Surface.safariExt.rawValue) {
        pending = PendingReflection(kind: .web(targetId, returnURL: returnURL),
                                    startedAt: startedAt, surface: surface)
    }

    func clear() { pending = nil }
}

struct PendingReflection: Identifiable, Equatable {
    enum Kind: Equatable {
        case app(UUID)         // normal per-app reflection
        case askApp            // all-apps action: ask which app was opened (0031)
        case incompleteSetup   // per-app action with no App selected (0031)
        case web(UUID, returnURL: URL?)   // Safari-extension interstitial hand-off (0033)
    }

    let id = UUID()
    let kind: Kind
    let startedAt: Date
    let surface: String
}
