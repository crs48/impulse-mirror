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
    static let monthlyProductId = "app.attentionmirror.app.pro.monthly"
    static let yearlyProductId = "app.attentionmirror.app.pro.yearly"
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
    /// `AttentionMirrorApp.init()`.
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
                await txn.finish()
                if txn.revocationDate != nil {
                    Log.review.notice("entitlement revoked — dropping the desk key")
                    ProvisionedKey.invalidate()
                }
            }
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

    func refresh() async {
        isSubscribed = await Entitlement.isSubscribed()
    }
}
