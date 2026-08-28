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

    /// Per-app: the action knew its app. Which face the screen wears — the
    /// intercept or the session question (0078) — is derived from `surface`,
    /// never passed separately: see `PendingReflection.mode`.
    func begin(targetId: UUID, startedAt: Date = Date(),
               surface: String = Surface.appIntent.rawValue) {
        // 0078 — our UI taking the foreground backgrounds the app underneath,
        // and iOS fires that app's Is Closed automation for it. Stamp every
        // presentation so the close guard can tell that phantom from a real
        // departure. Not for the session question's own body-tap: the app it
        // asks about is already closed, and the stamp would suppress the next
        // real close for no reason.
        if surface != Surface.closeIntent.rawValue {
            InterceptPresentGuard.stamp(targetId, at: startedAt)
        }
        pending = PendingReflection(kind: .app(targetId), startedAt: startedAt, surface: surface)
    }

    /// Per-app action fired with no App selected (0031): incomplete setup — show how
    /// to fix it (no reflection).
    func beginIncompleteSetup(startedAt: Date = Date(), surface: String = "appIntentIncomplete") {
        InterceptPresentGuard.stampAny(at: startedAt)   // 0078 — see begin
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

    func clear() { pending = nil }
}

/// Which face the reflection screen wears (0078). Not persisted anywhere —
/// provenance is the `surface` string on the Reach; this only shapes the UI.
enum ReflectionMode: String, Equatable {
    /// The intercept: "Why are you reaching for X?", asked before the app.
    case beforeOpening
    /// The session question: "How do you feel about your time on X?", asked
    /// after the app closed. Past-tense guided script, no way back into the
    /// app from this screen (they just left it on purpose).
    case afterClosing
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

    /// DERIVED from `surface`, never stored (0078 review): the two were one
    /// fact expressed twice, and the incoherent combination — a `closeIntent`
    /// reflection wearing the intercept's "Skip & Open" face — was the easy
    /// mistake. Now it is unrepresentable.
    var mode: ReflectionMode {
        surface == Surface.closeIntent.rawValue ? .afterClosing : .beforeOpening
    }
}
