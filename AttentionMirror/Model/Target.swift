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
    /// Soft on/off for the tracked set (0016). Untracking hides the app from the
    /// picker + active stats but KEEPS the row and its attempts, so history is never
    /// lost and tracking can be turned back on. Defaulted so existing stores migrate.
    var isTracked: Bool = true
    var sortOrder: Int
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Attempt.target)
    var attempts: [Attempt] = []

    /// We can only deep-link the user back when we know the app's URL scheme (0016).
    var canDeepLink: Bool { !urlScheme.isEmpty }

    init(displayName: String,
         urlScheme: String,
         sfSymbol: String = "app.dashed",
         isSensitive: Bool = false,
         isPro: Bool = false,
         isTracked: Bool = true,
         sortOrder: Int = 0) {
        self.id = UUID()
        self.displayName = displayName
        self.urlScheme = urlScheme
        self.sfSymbol = sfSymbol
        self.isSensitive = isSensitive
        self.isPro = isPro
        self.isTracked = isTracked
        self.sortOrder = sortOrder
        self.createdAt = Date()
    }
}
