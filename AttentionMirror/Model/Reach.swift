import Foundation
import SwiftData

/// One distinct attempt to use a tracked app — a cooldown-bounded *session*, not a raw
/// tap (0045). Repeated foregrounds inside the same cooldown window don't create new
/// reaches; they attach as `Open` children of the one reach.
///
/// A reach and an open are orthogonal, and `intercepted` is a third independent axis.
/// The three firing shapes map onto this cleanly:
///
/// - **interception** — we interposed the reflection screen (`intercepted == true`). A
///   reach the instant it shows, whether or not the user writes anything. Becomes an
///   *open* only if a later firing (their "proceed", or a switcher return) attaches an
///   `Open`.
/// - **cooldown** — the app opened inside the window a prior reach left; recorded as an
///   `Open` on *that* reach, not as a new reach.
/// - **paused** — the app slid open while globally paused, no screen (`intercepted ==
///   false`): a reach that carries one coincident `Open`.
///
/// `surface` records how it was triggered ("appIntent", "safariExt", "manual", …).
/// Reflection text lives here and nowhere else (0045).
@Model
final class Reach {
    @Attribute(.unique) var id: UUID
    var target: Target?
    /// The website this reach was for (0033) — set instead of `target` when the Safari
    /// extension triggered it (`surface == "safariExt"`).
    var webTarget: WebTarget?
    var at: Date
    var surface: String            // "appIntent" | "safariExt" | "manual" | …
    var intercepted: Bool          // did we show the reflection screen? false = slid through while paused
    var reflection: String?        // the user's words (free-form); nil = skipped / not intercepted
    var inputMethod: String?       // "typed" | "spoken" | "mixed"; nil when there are no words
    var isSensitive: Bool          // from the target; gates sharing/export of `reflection`
    /// Every actual app-foreground event for this reach. Multiple when the app was
    /// re-opened inside the cooldown window.
    @Relationship(deleteRule: .cascade, inverse: \Open.reach) var opens: [Open] = []

    init(target: Target? = nil,
         webTarget: WebTarget? = nil,
         at: Date,
         surface: String = "appIntent",
         intercepted: Bool,
         reflection: String? = nil,
         inputMethod: String? = nil,
         isSensitive: Bool = false) {
        self.id = UUID()
        self.target = target
        self.webTarget = webTarget
        self.at = at
        self.surface = surface
        self.intercepted = intercepted
        self.reflection = reflection
        self.inputMethod = inputMethod
        self.isSensitive = isSensitive
        self.opens = []
    }
}

/// One actual app-foreground event, a child of the `Reach` (session) it belongs to
/// (0045). Every open has a parent reach — to open the app you had to attempt it.
@Model
final class Open {
    @Attribute(.unique) var id: UUID
    var at: Date
    var reach: Reach?

    init(at: Date) {
        self.id = UUID()
        self.at = at
    }
}

/// `Reach.surface` values that carry semantics beyond provenance.
enum Surface {
    /// A reflection the user started deliberately from the mirror (0035): journaling,
    /// not a reach for the app. It counts as a reach only if it ended in an open (they
    /// continued on). The counting rule lives in `MirrorStats.reaches`.
    static let manual = "manual"
}

/// `Reach.inputMethod` — provenance of the words, for later analysis.
enum InputMethod {
    static let typed = "typed"       // keyboard only
    static let spoken = "spoken"     // recorded + transcribed, no manual edits
    static let mixed = "mixed"       // both: typed and spoken contributed
}
