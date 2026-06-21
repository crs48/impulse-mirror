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
    private let lapsedKey = "entitlements.proLapsed"

    var isPro: Bool {
        didSet { UserDefaults.standard.set(isPro, forKey: key) }
    }

    /// Drives 0003's read-only Pro-lapse behavior: a lapsed user keeps *viewing*
    /// their data (we never delete history) but can't author new content.
    var proLapsed: Bool {
        didSet { UserDefaults.standard.set(proLapsed, forKey: lapsedKey) }
    }

    private init() {
        isPro = UserDefaults.standard.object(forKey: key) as? Bool ?? true
        proLapsed = UserDefaults.standard.bool(forKey: lapsedKey)
    }

    /// Pro features are usable when subscribed and not lapsed.
    var canAuthor: Bool { isPro && !proLapsed }
    /// Lapsed users still see their mirror (read-only).
    var canViewMirror: Bool { isPro || proLapsed }

    /// Free tier covers a couple of apps; Pro is unlimited (0006).
    let freeAppLimit = 2

    /// Prototype-only "purchase" / restore — flips the local flags.
    func simulatePurchase() { isPro = true; proLapsed = false }
    func simulateFreeTier() { isPro = false; proLapsed = false }
    func simulateLapse() { isPro = false; proLapsed = true }
}
