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
    var reasonId: UUID?            // nil = no reason picked
    var reasonLabel: String?
    var canonicalKey: String?      // 0003 seam (mirror aggregates on this later)
    var outcome: String           // "opened" (confirmed) | "attempted" (unconfirmed)
    var startedAt: Date
    var secondsToDecide: Double
    var surface: String           // "appIntent" | "preview" — 0002/0004 seam

    init(target: Target?,
         reasonId: UUID?,
         reasonLabel: String?,
         canonicalKey: String?,
         outcome: String,
         startedAt: Date,
         secondsToDecide: Double,
         surface: String = "appIntent") {
        self.id = UUID()
        self.target = target
        self.reasonId = reasonId
        self.reasonLabel = reasonLabel
        self.canonicalKey = canonicalKey
        self.outcome = outcome
        self.startedAt = startedAt
        self.secondsToDecide = secondsToDecide
        self.surface = surface
    }
}

enum Outcome {
    static let opened = "opened"         // confirmed: the user tapped Open
    static let attempted = "attempted"   // unconfirmed: reached for it, open not confirmed
}
