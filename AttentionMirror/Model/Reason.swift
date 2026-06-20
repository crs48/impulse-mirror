import Foundation
import SwiftData

/// A reason the user might open a target app.
///
/// The model is tree-ready (`parentReasonId`) and carries a `canonicalKey`,
/// both seams for 0003 (custom paths + on-device canonical tagging). In the
/// MVP reasons are flat and `canonicalKey == label.lowercased()`.
@Model
final class Reason {
    @Attribute(.unique) var id: UUID
    var label: String
    var canonicalKey: String       // == label.lowercased() in v0 — 0003 seam
    var parentReasonId: UUID?      // nil in v0 — 0003 tree seam
    var sortOrder: Int
    var isSeed: Bool

    init(label: String,
         canonicalKey: String? = nil,
         sortOrder: Int = 0,
         isSeed: Bool = true) {
        self.id = UUID()
        self.label = label
        self.canonicalKey = canonicalKey ?? label.lowercased()
        self.parentReasonId = nil
        self.sortOrder = sortOrder
        self.isSeed = isSeed
    }
}
