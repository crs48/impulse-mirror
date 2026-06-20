import Foundation
import SwiftData

/// A target app the user wants to reflect on before opening.
///
/// `isSensitive` / `isPro` are unused in the MVP — they are seams for
/// 0002 (sensitive/NSFW gating) and 0006 (monetization) respectively.
@Model
final class Target {
    @Attribute(.unique) var id: UUID
    var displayName: String
    var urlScheme: String          // e.g. "instagram://"
    var sfSymbol: String
    var isSensitive: Bool          // UNUSED in v0 — 0002 seam
    var isPro: Bool                // UNUSED in v0 — 0006 seam
    var sortOrder: Int
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Attempt.target)
    var attempts: [Attempt] = []

    init(displayName: String,
         urlScheme: String,
         sfSymbol: String = "app.dashed",
         isSensitive: Bool = false,
         isPro: Bool = false,
         sortOrder: Int = 0) {
        self.id = UUID()
        self.displayName = displayName
        self.urlScheme = urlScheme
        self.sfSymbol = sfSymbol
        self.isSensitive = isSensitive
        self.isPro = isPro
        self.sortOrder = sortOrder
        self.createdAt = Date()
    }
}
