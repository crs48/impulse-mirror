import Foundation
import Observation

/// Single source of truth for Pro gating (0006). RevenueCat/StoreKit is deferred
/// (needs an account); the prototype defaults to **unlocked** so everything is
/// visible, with a Settings toggle to preview the free tier and exercise the gates.
@MainActor
@Observable
final class Entitlements {
    static let shared = Entitlements()

    private let key = "entitlements.pro"

    var isPro: Bool {
        didSet { UserDefaults.standard.set(isPro, forKey: key) }
    }

    private init() {
        isPro = UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    /// Later: drives 0003's read-only Pro-lapse behavior.
    var proLapsed: Bool { false }

    /// Free tier covers a couple of apps; Pro is unlimited (0006).
    let freeAppLimit = 2

    /// Prototype-only "purchase" / restore — flips the local flag.
    func simulatePurchase() { isPro = true }
    func simulateFreeTier() { isPro = false }
}
