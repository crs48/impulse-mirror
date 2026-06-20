import Foundation

/// Single source of truth for Pro gating (0006 seam).
///
/// In the MVP everything is unlocked (`isPro == true`) and nothing is gated,
/// but feature code should read `Entitlements.shared.isPro` where Pro gating
/// will later live, so RevenueCat (0006) slots in without touching call sites.
@MainActor
@Observable
final class Entitlements {
    static let shared = Entitlements()
    private init() {}

    /// MVP: always true. Later: backed by RevenueCat (0006).
    var isPro: Bool { true }

    /// MVP: always false. Later: drives 0003's read-only Pro-lapse behavior.
    var proLapsed: Bool { false }
}
