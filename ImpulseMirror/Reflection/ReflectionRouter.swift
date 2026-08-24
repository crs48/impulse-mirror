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
    ///
    /// Always an ordinary, animated presentation. A first fix for the
    /// arrival flash (below) disabled the presentation animation here, and
    /// the cover stopped appearing at all: the intent's escalation sets
    /// `pending` while the scene is still activating, and an un-animated
    /// presentation from a view not yet in the window hierarchy is refused
    /// where an animated one is queued and survives. The flash is handled by
    /// `shieldsArrival` instead.
    func begin(targetId: UUID, startedAt: Date = Date(), surface: String = Surface.appIntent.rawValue) {
        pending = PendingReflection(kind: .app(targetId), startedAt: startedAt, surface: surface)
    }

    /// Per-app action fired with no App selected (0031): incomplete setup — show how
    /// to fix it (no reflection).
    func beginIncompleteSetup(startedAt: Date = Date(), surface: String = "appIntentIncomplete") {
        pending = PendingReflection(kind: .incompleteSetup, startedAt: startedAt, surface: surface)
    }

    /// Web target (0033): the user tapped "Reflect in Impulse Mirror" on the
    /// Safari interstitial. `returnURL` is the page they were opening, so
    /// "continue" can hand them back to Safari exactly where they left.
    func beginWeb(targetId: UUID, returnURL: URL? = nil,
                  startedAt: Date = Date(), surface: String = Surface.safariExt.rawValue) {
        pending = PendingReflection(kind: .web(targetId, returnURL: returnURL),
                                    startedAt: startedAt, surface: surface)
    }

    /// Whether the root should hold plain paper over its content while this
    /// reflection presents (0078, Ananta): an arrival caused from OUTSIDE the
    /// app — the intent's escalation, a deep link, the Safari hand-off — used
    /// to slide up over live UI, flashing whatever stood beneath (during a
    /// connect test, the very report the reach had just created). The shield
    /// appears with the state change, instantly, so the slide reveals quiet
    /// surface instead. A reflection the user starts by hand keeps its view
    /// of the screen that launched it: that slide answers a tap.
    var shieldsArrival: Bool {
        guard let pending else { return false }
        return pending.surface != Surface.manual.rawValue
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
