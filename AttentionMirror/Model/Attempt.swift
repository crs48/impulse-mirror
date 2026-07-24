import Foundation
import SwiftData

/// One automation **firing** (0044). Every reach for a tracked app fires the
/// automation and produces one row; `outcome` records which kind of firing it was,
/// read straight off what the gate did rather than inferred from our UI:
///
/// - `interception` — we interposed the reflection screen. A reach. Carries the
///   reflection text (`reasonLabel` + `canonicalKey`) if the user wrote/spoke
///   something. Becomes an "open" only if a `cooldown` open links back to it.
/// - `cooldown` — the app actually opened inside the resolution window a prior
///   interception left. The *open* of that reach; `resolvesId` points at it. Not a
///   reach itself.
/// - `paused` — the app slid open while globally paused, with no interception. Both
///   a reach and an open (same row).
///
/// `surface` records how it was triggered ("appIntent", "safariExt", "manual", …).
@Model
final class Attempt {
    @Attribute(.unique) var id: UUID
    var target: Target?
    /// The website this reflection was for (0033) — set instead of `target` when
    /// the Safari extension triggered it (`surface == "safariExt"`).
    var webTarget: WebTarget? = nil
    var reasonLabel: String?       // the reflection text (free-form), if any
    var canonicalKey: String?      // on-device canonical tag (mirror aggregates on this)
    var outcome: String           // Outcome: interception | cooldown | paused
    /// For a `cooldown` open: the `interception` it resolved (the reach it opened).
    /// nil for interceptions and paused opens.
    var resolvesId: UUID? = nil
    var startedAt: Date
    var surface: String           // "appIntent" | "safariExt" | "manual" | …

    init(target: Target?,
         webTarget: WebTarget? = nil,
         reasonLabel: String?,
         canonicalKey: String?,
         outcome: String,
         resolvesId: UUID? = nil,
         startedAt: Date,
         surface: String = "appIntent") {
        self.id = UUID()
        self.target = target
        self.webTarget = webTarget
        self.reasonLabel = reasonLabel
        self.canonicalKey = canonicalKey
        self.outcome = outcome
        self.resolvesId = resolvesId
        self.startedAt = startedAt
        self.surface = surface
    }
}

/// `Attempt.surface` values that carry semantics beyond provenance.
enum Surface {
    /// A reflection the user started deliberately from the mirror (0035): journaling,
    /// not a reach for the app. It counts as a reach only if it resolved to an open
    /// (they continued on). The counting rule lives in `MirrorStats.reaches`.
    static let manual = "manual"
}

enum Outcome {
    static let interception = "interception"  // present firing: a reach; open iff resolved
    static let cooldown = "cooldown"          // resolving open (see `resolvesId`)
    static let paused = "paused"              // fresh open: a reach AND an open

    /// Firings that are confirmed opens (the app came up).
    static let opens: Set<String> = [cooldown, paused]
}
