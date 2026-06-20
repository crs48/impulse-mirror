import Foundation
import SwiftData

/// A single logged reflection: the user went to open a target and either
/// proceeded ("opened") or backed out ("dismissed").
///
/// `surface` records how the reflection was triggered. In the MVP it is
/// always "appIntent" (or "preview" for the in-app preview route); it is a
/// seam for 0002 (web/safariExt) and 0004 (check-ins).
@Model
final class Attempt {
    @Attribute(.unique) var id: UUID
    var target: Target?
    var reasonId: UUID?            // nil = dismissed without picking a reason
    var reasonLabel: String?
    var canonicalKey: String?      // 0003 seam (mirror aggregates on this later)
    var outcome: String           // "opened" | "dismissed"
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
    static let opened = "opened"
    static let dismissed = "dismissed"
}
