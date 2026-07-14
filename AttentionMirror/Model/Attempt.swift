import Foundation
import SwiftData

/// A single logged reflection (an *attempt*): the user reached for a target and we
/// showed the reflection. `outcome` records only what we can be sure of — a
/// confirmed open ("opened", they tapped Open) vs an unconfirmed attempt
/// ("attempted"); we can't know whether an unconfirmed attempt was later opened.
///
/// `surface` records how the reflection was triggered. In the MVP it is
/// always "appIntent" (or "preview" for the in-app preview route); it is a
/// seam for 0002 (web/safariExt) and 0004 (check-ins).
@Model
final class Attempt {
    @Attribute(.unique) var id: UUID
    var target: Target?
    /// The website this reflection was for (0033) — set instead of `target` when
    /// the Safari extension triggered it (`surface == "safariExt"`). Optional +
    /// defaulted so older rows migrate lightweight.
    var webTarget: WebTarget? = nil
    var reasonId: UUID?            // nil = no reason picked
    var reasonLabel: String?
    var canonicalKey: String?      // 0003 seam (mirror aggregates on this later)
    var outcome: String           // "opened" (confirmed) | "attempted" (unconfirmed)
    var startedAt: Date
    var secondsToDecide: Double
    var surface: String           // "appIntent" | "preview" — 0002/0004 seam

    // 0024 — the analysis substrate: which dialogue tree ran, the path through it,
    // and the optional feeling marked at close. All optional + defaulted so the
    // migration is additive (lightweight) and older rows simply have nil.
    var treeId: String?           // e.g. "instagram.bored.comparison"
    var nodePath: String?         // compact breadcrumb, e.g. "root>ofWhat>compare"
    var feeling: String?          // chosen mood emoji at close, if any
    var probesShown: String?      // 0025 — comma-joined probe ids woven this session

    init(target: Target?,
         webTarget: WebTarget? = nil,
         reasonId: UUID?,
         reasonLabel: String?,
         canonicalKey: String?,
         outcome: String,
         startedAt: Date,
         secondsToDecide: Double,
         surface: String = "appIntent") {
        self.id = UUID()
        self.target = target
        self.webTarget = webTarget
        self.reasonId = reasonId
        self.reasonLabel = reasonLabel
        self.canonicalKey = canonicalKey
        self.outcome = outcome
        self.startedAt = startedAt
        self.secondsToDecide = secondsToDecide
        self.surface = surface
    }
}

/// `Attempt.surface` values that carry semantics beyond provenance. Most surfaces
/// are plain provenance strings ("appIntent", "appIntentAllApps", "deepLink",
/// "macAppOpen", "safariExt", "preview", "onboardingDemo"); the ones that change
/// how a row is *counted* get a constant here so call sites can't drift.
enum Surface {
    /// A reflection the user started deliberately from the mirror (0035): that is
    /// journaling, not a reach for the app. Its content (reason, tree path, feeling,
    /// journal entries) persists like any session's, but it must not inflate the
    /// reach statistics. The counting rule lives in `Attempt.isCountedReach`.
    static let manual = "manual"
}

extension Attempt {
    /// **The reach-counting rule (0035), in one place — use this, never inline it.**
    ///
    /// A manual reflection (started from the mirror, `Surface.manual`) counts as a
    /// reach only if it resolved to a confirmed open: continuing to the app turned
    /// the journaling session into a real reach. Every other surface is a reach by
    /// definition (the automation fired because the user opened the app).
    ///
    /// Consumers: the mirror's counts, trend, time-of-day chart, and reason buckets,
    /// and the chat's "reached N times today" headline all filter on this.
    var isCountedReach: Bool {
        surface != Surface.manual || outcome == Outcome.opened
    }
}

enum Outcome {
    static let opened = "opened"         // confirmed: the user tapped Open
    static let attempted = "attempted"   // unconfirmed: reached for it, open not confirmed
    // 0035 — confirmed opens that passed through *silently* (nothing interposed, so
    // the app simply opened): no reason, no dialogue, secondsToDecide 0. Distinct
    // values so reason breakdowns can keep grouping "opened" rows only, while day
    // counts treat all three as opens (see `allOpens`).
    static let paused = "paused"         // confirmed open while interceptions were paused
    static let cooldown = "cooldown"     // confirmed open inside the re-trigger guard window

    /// Every outcome that is a confirmed open (0035): a reflected-then-opened row
    /// plus the two silent pass-throughs. The single source of truth for "counts
    /// as an open" — day counts and the Opened stat use this so the dashboard and
    /// `MirrorStats` can't disagree. Reason breakdowns deliberately stay `opened`-
    /// only (silent opens carry no reason).
    static let allOpens: Set<String> = [opened, paused, cooldown]
}
