import Foundation
import Observation
import SwiftUI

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
        present(PendingReflection(kind: .app(targetId), startedAt: startedAt, surface: surface),
                // The one surface where the user tapped a button INSIDE the
                // app and watches the cover answer it. Every other arrival
                // foregrounds the app from outside, where the slide leaks.
                animated: surface == Surface.manual.rawValue)
    }

    /// Per-app action fired with no App selected (0031): incomplete setup — show how
    /// to fix it (no reflection).
    func beginIncompleteSetup(startedAt: Date = Date(), surface: String = "appIntentIncomplete") {
        present(PendingReflection(kind: .incompleteSetup, startedAt: startedAt, surface: surface),
                animated: false)
    }

    /// Web target (0033): the user tapped "Reflect in Impulse Mirror" on the
    /// Safari interstitial. `returnURL` is the page they were opening, so
    /// "continue" can hand them back to Safari exactly where they left.
    func beginWeb(targetId: UUID, returnURL: URL? = nil,
                  startedAt: Date = Date(), surface: String = Surface.safariExt.rawValue) {
        present(PendingReflection(kind: .web(targetId, returnURL: returnURL),
                                  startedAt: startedAt, surface: surface),
                animated: false)
    }

    /// An arrival caused from OUTSIDE the app — the intent's escalation, a
    /// deep link, the Safari hand-off — presents with no animation (0078,
    /// Ananta): the app is being foregrounded BY the event, and the slide-up
    /// played over live UI, leaking a flash of whatever stood beneath. During
    /// a connect test that was the very report the reach had just created.
    /// Foregrounding lands already wearing the mirror; only a reflection the
    /// user starts by hand keeps its slide, because that one answers a tap.
    private func present(_ reflection: PendingReflection, animated: Bool) {
        guard !animated else {
            pending = reflection
            return
        }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { pending = reflection }
    }

    func clear() { pending = nil }
}

struct PendingReflection: Identifiable, Equatable {
    enum Kind: Equatable {
        case app(UUID)         // normal per-app reflection
        case incompleteSetup   // per-app action with no App selected (0031)
        case web(UUID, returnURL: URL?)   // Safari-extension interstitial hand-off (0033)
    }

    let id = UUID()
    let kind: Kind
    let startedAt: Date
    let surface: String
}
