import Foundation
import StoreKit

/// The paid gate (0043 Move 1, landed at last by 0061).
///
/// **The only file in the app that imports StoreKit**, and that is a property
/// worth defending rather than an accident. `ProvisionedKey` deliberately does
/// not import it — that is what keeps the desk protocol testable with a stub
/// `URLSession` and compilable on every platform the app targets. Everything
/// downstream of `currentJWS()` (the resolver, the coordinator, the writer)
/// already exists and does not change shape because a purchase now precedes it.
///
/// Two products, one question: does this install hold a current entitlement, and
/// what is the JWS that proves it? The desk answers the rest.
///
/// ## Why `currentEntitlements` and not a stored purchase result
///
/// `Transaction.currentEntitlements` is the state-of-the-world query, and it
/// already accounts for expiry, refunds, revocation, upgrades and Family
/// Sharing. A purchase result cached at buy time accounts for none of them, and
/// every app that has tried has rediscovered the same class of bug: a refunded
/// subscriber who still holds a receipt. We ask Apple every time we need proof;
/// asking is cheap and local.
enum Entitlement {
    /// The auto-renewable products — the same service at two durations, in
    /// ONE subscription group at the same level, so switching either way is a
    /// crossgrade that takes effect at the next renewal (launch runbook 3b).
    /// Every id here must be in the desk's `PRODUCT_IDS` — `issueKey` refuses
    /// a transaction for anything else, which is the check that makes a JWS
    /// for some *other* app's subscription useless here.
    static let monthlyProductId = "com.impulsemirror.app.pro.monthly"
    static let yearlyProductId = "com.impulsemirror.app.pro.yearly"
    static let productIds: Set<String> = [monthlyProductId, yearlyProductId]

    /// The proof to hand the desk, or nil when nobody has paid.
    ///
    /// Returns the **JWS**, not the decoded transaction: the desk verifies the
    /// signature itself and we have no business deciding what a valid
    /// subscription looks like on the device, where the answer can be edited.
    /// `.unverified` results are skipped for the same reason — passing one on
    /// would only move the refusal to the desk, one round trip later.
    static func currentJWS() async -> String? {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let txn) = result, productIds.contains(txn.productID) else { continue }
            return result.jwsRepresentation
        }
        return nil
    }

    /// Whether this install can generate a weekly review. Synchronous callers
    /// (status copy, the paywall's own state) want `EntitlementState`, which
    /// memoizes this; this is the truth it memoizes.
    static func isSubscribed() async -> Bool {
        await currentJWS() != nil
    }

    /// The products, for a paywall that wants to show real prices rather than
    /// hardcoded ones. Sorted cheapest first — monthly, then yearly — so the
    /// paywall's order is stable rather than whatever order the store answers
    /// in. Empty when the store has nothing under these ids — an unconfigured
    /// App Store Connect, or a build with no StoreKit configuration in the
    /// Simulator.
    static func products() async throws -> [Product] {
        try await Product.products(for: productIds).sorted { $0.price < $1.price }
    }

    /// Buy. Returns the JWS on success, so the caller can provision immediately
    /// rather than waiting for the next wake: somebody who just paid should not
    /// have to wait until Sunday to find out whether it worked.
    ///
    /// `userCancelled` and `pending` both return nil, and neither is an error —
    /// Ask to Buy leaves a purchase `pending` for as long as a parent takes to
    /// answer it, and `Transaction.updates` is what delivers the result when
    /// they do.
    @discardableResult
    static func purchase(_ product: Product) async throws -> String? {
        switch try await product.purchase() {
        case .success(let verification):
            guard case .verified(let txn) = verification else { return nil }
            await txn.finish()
            return verification.jwsRepresentation
        case .userCancelled, .pending:
            return nil
        @unknown default:
            return nil
        }
    }

    /// Renewals, revocations, refunds and resolved Ask-to-Buy purchases that
    /// arrive while the app is running. Started once from
    /// `ImpulseMirrorApp.init()`.
    ///
    /// **It does not provision.** Its whole job is to drop a key the entitlement
    /// no longer justifies, so the next wake re-provisions with a fresh proof.
    /// Provisioning from a detached task would race `ensureProvisioned`'s
    /// in-flight coalescing, which is the mechanism that stops two wake sources
    /// minting two keys — and the pilot already paid for that lesson once.
    ///
    /// Unfinished transactions are finished here, which is also what makes this
    /// the required listener rather than a nicety: StoreKit re-delivers an
    /// unfinished transaction on every launch forever.
    @discardableResult
    static func startListening() -> Task<Void, Never> {
        Task.detached {
            for await result in Transaction.updates {
                guard case .verified(let txn) = result else { continue }
                // Study consumables are settled by StudyPurchase, which
                // provisions BEFORE finishing (0079): finishing one here
                // would consume the redelivery that makes a crash between
                // purchase and provision self-heal. Skip them entirely —
                // their listener-side settle is `resumeUnfinished()`.
                if StudyPurchase.productIds.contains(txn.productID) { continue }
                await txn.finish()
                if txn.revocationDate != nil {
                    Log.review.notice("entitlement revoked — dropping the desk key")
                    ProvisionedKey.invalidate()
                }
            }
        }
    }

    /// Restore (0069). `AppStore.sync()` is the only thing that belongs behind
    /// a Restore button in StoreKit 2 — `currentEntitlements` already reflects
    /// a subscription on a new device without it. It exists because Apple
    /// requires the button (3.1.1), and because it is the escape hatch when a
    /// receipt genuinely needs refreshing.
    ///
    /// Lives here rather than in the paywall because the paywall stopped being
    /// the only door: Settings offers Restore in every entitlement state,
    /// including the `nil` where StoreKit has not answered yet — which is
    /// precisely the state where a returning subscriber needs it most.
    /// Returns whether a subscription was found; the caller owns the copy.
    static func restore() async -> Bool {
        try? await AppStore.sync()
        guard let jws = await currentJWS() else { return false }
        // Provision in the same breath, exactly like a fresh purchase:
        // somebody who just restored should not wait until Sunday to learn
        // whether it worked.
        _ = try? await ProvisionedKey.obtainEntitled(jws: jws)
        return true
    }

    /// The full picture, for screens that talk to a person (0069).
    ///
    /// Deliberately a plain struct rather than `Product.SubscriptionInfo.Status`
    /// passed around: views stay free of StoreKit types, and the copy that
    /// depends on a phase (`WeeklyReviewStatus`, the Settings section) becomes
    /// testable, because a `SubscriptionSnapshot` can be constructed in a test
    /// and a `Status` cannot.
    ///
    /// **Not a minting input.** `currentJWS()` remains the only thing
    /// provisioning consults; a snapshot is for sentences, never for keys.
    static func snapshot() async -> SubscriptionSnapshot? {
        guard let products = try? await products(), !products.isEmpty,
              let statuses = try? await products.first?.subscription?.status,
              !statuses.isEmpty
        else { return nil }
        // One subscription group, so any product's `subscription` answers for
        // the group — the statuses cover both plans, and Family Sharing can
        // put several rows here. Map each, then keep the most alive.
        let candidates = statuses.compactMap { status -> SubscriptionSnapshot? in
            guard case .verified(let renewal) = status.renewalInfo,
                  case .verified(let txn) = status.transaction,
                  productIds.contains(txn.productID)
            else { return nil }
            let product = products.first { $0.id == txn.productID }
            let phase: SubscriptionSnapshot.Phase
            let until: Date?
            switch status.state {
            case .subscribed:
                phase = renewal.willAutoRenew ? .subscribed : .cancelled
                until = renewal.willAutoRenew
                    ? (renewal.renewalDate ?? txn.expirationDate)
                    : txn.expirationDate
            case .inGracePeriod:
                phase = .gracePeriod
                until = renewal.gracePeriodExpirationDate ?? txn.expirationDate
            case .inBillingRetryPeriod:
                phase = .billingRetry
                until = nil
            case .revoked:
                phase = .revoked
                until = nil
            default: // .expired, and anything Apple adds later
                phase = .expired
                until = txn.expirationDate
            }
            return SubscriptionSnapshot(
                phase: phase,
                productId: txn.productID,
                planName: txn.productID == yearlyProductId ? "Yearly" : "Monthly",
                price: product?.displayPrice,
                until: until,
                transactionId: txn.id)
        }
        return SubscriptionSnapshot.pick(candidates)
    }
}

/// What a screen can truthfully say about the subscription (0069).
///
/// `EntitlementState.isSubscribed` answers "may this install generate?", which
/// is one bit. This answers everything else a person asks about money: which
/// plan, what it costs, when it renews or ends, and whether a declined card is
/// currently eating into a grace period — the one state where the app has
/// something useful to say and previously said nothing.
struct SubscriptionSnapshot: Equatable {
    enum Phase: Equatable {
        /// Paid, auto-renew on. `until` is the next renewal.
        case subscribed
        /// Still entitled, auto-renew off. `until` is when reviews stop.
        case cancelled
        /// A charge failed and Apple is retrying; still entitled until
        /// `until`. Fixable by the subscriber in thirty seconds — if told.
        case gracePeriod
        /// A charge failed and the entitlement is already gone; Apple is
        /// still retrying, so it may come back without a repurchase.
        case billingRetry
        case expired
        case revoked
    }

    var phase: Phase
    var productId: String
    /// "Monthly" / "Yearly" — the duration, because both products share the
    /// display name "Impulse Mirror Pro".
    var planName: String
    /// Localized, from the store — or nil when the catalog did not resolve.
    var price: String?
    /// The date the phase points at: renewal, end of service, or end of grace.
    var until: Date?
    /// Apple's transaction id, for `refundRequestSheet`.
    var transactionId: UInt64?

    /// Still entitled to a weekly review right now?
    var isEntitled: Bool {
        switch phase {
        case .subscribed, .cancelled, .gracePeriod: true
        case .billingRetry, .expired, .revoked: false
        }
    }

    /// The most-alive candidate wins. Family Sharing (or a crossgrade caught
    /// mid-flight) can produce several status rows for one group; the one that
    /// still entitles is the one worth describing.
    static func pick(_ candidates: [SubscriptionSnapshot]) -> SubscriptionSnapshot? {
        candidates.min { rank($0.phase) < rank($1.phase) }
    }

    private static func rank(_ phase: Phase) -> Int {
        switch phase {
        case .subscribed: 0
        case .gracePeriod: 1
        case .cancelled: 2
        case .billingRetry: 3
        case .expired: 4
        case .revoked: 5
        }
    }
}

/// The entitlement, readable synchronously by a view.
///
/// `currentEntitlements` is an `AsyncSequence`, and SwiftUI bodies are not. This
/// is the one-line bridge: an observable cache that a view can read and a `.task`
/// can refresh. Deliberately **not** a source of truth — `currentJWS()` is
/// consulted afresh every time a key is provisioned, so a stale cache can make
/// the UI wrong for a moment but can never mint a key for a lapsed subscriber.
@MainActor
@Observable
final class EntitlementState {
    static let shared = EntitlementState()

    /// Nil until the first refresh completes, so a paywall can distinguish
    /// "not subscribed" from "we have not looked yet" and avoid flashing the ask
    /// at a subscriber on every launch.
    private(set) var isSubscribed: Bool?

    /// The full picture (0069) — plan, price, renewal date, phase. Nil until
    /// the first refresh, and nil whenever the store has nothing to say (no
    /// catalog in an unconfigured Simulator, never subscribed). Same caveat as
    /// `isSubscribed`: a cache for sentences, never a source of truth for keys.
    private(set) var snapshot: SubscriptionSnapshot?

    func refresh() async {
        isSubscribed = await Entitlement.isSubscribed()
        snapshot = await Entitlement.snapshot()
    }
}
