import Foundation
import StoreKit

// StoreKit is imported here deliberately. Since WP10 deleted the subscription
// (Entitlement.swift, PaywallView.swift — 0079's "delete it while it has zero
// subscribers"), this file is the app's ONLY purchase mechanics, and the
// quarantine discipline their headers defended now lives here: StoreKit stays
// out of ProvisionedKey, the desk protocol, and everything downstream, so all
// of it stays testable with a stubbed URLSession and compiles on every
// platform. (`OnboardingPurchaseStep` imports StoreKit for `Product` display
// values only; it never talks to the store.) A consumable's proof model is
// purchase-time rather than entitlement-time (0079 finding 1) — a finished
// consumable never appears in `Transaction.currentEntitlements`, which is why
// the subscription's entitlement-time design could not be reused.

/// The week-study purchase (0079/0082, WP4): two consumables, tier-selected on
/// the device, provisioned against the desk BEFORE the transaction finishes.
///
/// ## The two products, and who picks between them (0082 finding 4)
///
/// `…study.first` ($14.99) sells the first study; `…study.repeat` ($9.99)
/// sells every later one. The selection rule is the client's: show `.first`
/// iff no study has ever been provisioned on this device. The desk cannot
/// enforce this — it has no accounts and no device ids — so it verifies the
/// purchase is real, makes each transaction worth exactly one study, and
/// records which tier actually paid. Prices are never hardcoded in UI: the
/// paywall renders live `Product.price` strings (0082), which is what
/// `products()` exists for.
///
/// ## Provision before finish() — the crash-healing order
///
/// The one moment a consumable's JWS is reliably in hand is the purchase
/// result. So: provision → record → `finish()`, in that order. A crash (or a
/// dead network) between purchase and provision leaves the transaction
/// unfinished, StoreKit re-delivers it on every launch, `resumeUnfinished()`
/// re-presents the same JWS, and the desk's per-transaction idempotency
/// returns the same credit — self-healing, with no double-charge possible.
/// Finishing first would invert that: a crash after `finish()` is a paid
/// purchase nobody remembers.
enum StudyPurchase {
    static let firstProductId = "com.impulsemirror.app.study.first"
    static let repeatProductId = "com.impulsemirror.app.study.repeat"
    static let productIds: Set<String> = [firstProductId, repeatProductId]

    static func productId(for tier: StudyTier) -> String {
        switch tier {
        case .first: firstProductId
        case .repeat: repeatProductId
        }
    }

    /// The tier-selection rule, whole (0082 finding 4): first iff no study has
    /// ever been provisioned on this device. Pure on its input so the rule is
    /// a one-line test, not a StoreKit exercise.
    @MainActor
    static func tier(history: StudyPurchaseHistory) -> StudyTier {
        history.hasEverProvisionedStudy ? .repeat : .first
    }

    /// What the desk answers at `/v1/study/provision`: the opaque study
    /// credit the device stores, the tier the ledger recorded, and the Apple
    /// transaction id it is keyed on. The credit is the credential the
    /// generate call presents later (WP5 wires that call); it proves "this
    /// purchase" and carries nothing about the person.
    struct Credit: Codable, Equatable, Sendable {
        let credit: String
        let tier: StudyTier
        let transactionId: String?
    }

    /// Exchange a consumable's JWS for a study credit. The desk verifies the
    /// signature itself — same division of labour as `ProvisionedKey.obtain`,
    /// and the same status vocabulary: a 403 is "no study is coming from this
    /// proof" (`.missingKey`), anything else non-200 is a transport fault.
    ///
    /// Idempotent by design on the desk side, so callers retry freely: the
    /// same JWS always returns the same credit.
    static func provision(jws: String,
                          session: URLSession = .shared) async throws -> Credit {
        var req = URLRequest(url: ProvisionedKey.deskBaseURL
            .appendingPathComponent("v1/study/provision"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["jws": jws])

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 { throw ReviewError.missingKey }
        guard status == 200 else {
            throw ReviewError.upstream(status: status, message: "study desk")
        }
        return try JSONDecoder().decode(Credit.self, from: data)
    }

    /// The ordering seam, kept free of StoreKit types so the property that
    /// matters — provision runs BEFORE finish, and a failed provision never
    /// finishes — is provable with plain closures (the ProvisionedKey test
    /// style) rather than a StoreKit session.
    ///
    /// `recordProvisioned` lands between the two: by the time the transaction
    /// finishes, the device remembers the study exists. A crash between
    /// provision and record is healed the same way as one before provision —
    /// the unfinished transaction re-delivers, and the desk re-issues the
    /// same credit.
    @MainActor
    @discardableResult
    static func settle(jws: String,
                       provision: (String) async throws -> Credit,
                       recordProvisioned: (Credit) -> Void,
                       finish: () async -> Void) async throws -> Credit {
        let credit = try await provision(jws)
        recordProvisioned(credit)
        await finish()
        return credit
    }

    /// Buy this device's next study. Selects the tier, purchases the matching
    /// consumable, and settles it (provision → record → finish).
    ///
    /// Returns nil for `userCancelled` and `pending` — neither is an error;
    /// an Ask to Buy resolution arrives later as an unfinished transaction and
    /// `resumeUnfinished()` settles it. Throws when the desk refuses or cannot
    /// be reached — the
    /// transaction is left UNFINISHED then, on purpose: StoreKit re-delivers
    /// it and the settle retries, so a bad network minute costs a retry, not
    /// $14.99.
    @MainActor
    @discardableResult
    static func purchase(history: StudyPurchaseHistory,
                         session: URLSession = .shared) async throws -> Credit? {
        let tier = tier(history: history)
        guard let product = try await Product.products(for: [productId(for: tier)]).first
        else { throw StudyPurchaseError.productUnavailable }

        switch try await product.purchase() {
        case .success(let verification):
            guard case .verified(let txn) = verification else { return nil }
            return try await settle(
                jws: verification.jwsRepresentation,
                provision: { try await provision(jws: $0, session: session) },
                // The vault write is what "the device remembers the study
                // exists" means concretely (WP5): the credit — the credential
                // the generate call presents at report time — lands in the
                // Keychain BEFORE the transaction finishes.
                recordProvisioned: { credit in
                    StudyCreditVault.store(credit)
                    history.recordProvisionedStudy()
                },
                finish: { await txn.finish() })
        case .userCancelled, .pending:
            return nil
        @unknown default:
            return nil
        }
    }

    /// Settle any study transactions a previous run left unfinished — the
    /// other half of provision-before-finish. Runs the same settle sequence;
    /// a provision that fails again leaves the transaction unfinished for the
    /// next launch, which is the retry loop working, not an error worth
    /// surfacing.
    ///
    /// `startListening()` deliberately skips study products so this is the
    /// ONLY code that finishes them. Wired at launch by `ImpulseMirrorApp`'s
    /// bootstrap task (WP5), behind the ProBeta gate — which is load-bearing
    /// for the test host exactly as the wake's gate is: a locked host never
    /// settles a test suite's transactions against the production desk.
    @MainActor
    static func resumeUnfinished(history: StudyPurchaseHistory,
                                 session: URLSession = .shared) async {
        for await result in Transaction.unfinished {
            guard case .verified(let txn) = result,
                  productIds.contains(txn.productID) else { continue }
            _ = try? await settle(
                jws: result.jwsRepresentation,
                provision: { try await provision(jws: $0, session: session) },
                recordProvisioned: { credit in
                    StudyCreditVault.store(credit)
                    history.recordProvisionedStudy()
                },
                finish: { await txn.finish() })
        }
    }

    /// The two products with live store prices, first tier first — for a
    /// paywall that must render `Product.price` strings and never a hardcoded
    /// "$14.99" (0082: the repeat price is a *representation* made at first
    /// purchase, and only the store knows what it is in this storefront).
    static func products() async throws -> [Product] {
        try await Product.products(for: productIds).sorted {
            // Stable order by tier, not by price: a regional price inversion
            // must not swap which card says "first study".
            ($0.id == firstProductId ? 0 : 1) < ($1.id == firstProductId ? 0 : 1)
        }
    }

    /// Restore (WP10, the 0075 property reinterpreted for consumables): walk
    /// the transaction history for a study purchase and re-present its JWS —
    /// the desk's per-transaction idempotency re-issues the SAME credit, which
    /// is the documented recovery path for a device that lost its local record
    /// (reinstall, or a vault lost between studies). A success re-vaults the
    /// credit and records the history, so tier selection answers `repeat` and
    /// `ProBeta.isActive` opens the studies surface without the access code —
    /// the consumable's version of "a restorer always reaches Manage/Restore".
    ///
    /// Finished consumables reach `Transaction.all` only because
    /// `SKIncludeConsumableInAppPurchaseHistory` is set in Info.plist
    /// (project.yml, per 0079's WWDC24 note); the newest matching purchase
    /// wins the one-slot vault. `AppStore.sync()` first, for the same reason
    /// the subscription's Restore called it: a fresh install has no history
    /// cached until Apple is asked.
    @MainActor
    @discardableResult
    static func restore(history: StudyPurchaseHistory,
                        session: URLSession = .shared) async -> Bool {
        try? await AppStore.sync()
        for await result in Transaction.all {
            guard case .verified(let txn) = result,
                  productIds.contains(txn.productID) else { continue }
            guard let credit = try? await provision(jws: result.jwsRepresentation,
                                                    session: session)
            else { continue }
            StudyCreditVault.store(credit)
            history.recordProvisionedStudy()
            return true
        }
        return false
    }

    /// The StoreKit transaction listener (0061's, inherited from the deleted
    /// `Entitlement` when WP10 removed the subscription). Started once from
    /// `ImpulseMirrorApp.init()`, and still required: a transaction that
    /// arrives while nothing is listening is re-delivered on every launch
    /// until something finishes it.
    ///
    /// It finishes every verified transaction EXCEPT study products —
    /// finishing one of those here would consume the redelivery that makes a
    /// crash between purchase and provision self-heal (`resumeUnfinished()`
    /// is their only settler; the exclusion is pinned from both directions in
    /// `StudyPurchaseTests`). With the subscription gone this normally sees
    /// nothing at all; what remains in its path is history — a beta device's
    /// sandbox subscription, say — which it quietly finishes and drops.
    @discardableResult
    static func startListening() -> Task<Void, Never> {
        Task.detached {
            for await result in Transaction.updates {
                guard case .verified(let txn) = result else { continue }
                if productIds.contains(txn.productID) { continue }
                await txn.finish()
            }
        }
    }
}

enum StudyPurchaseError: Error, Equatable {
    /// The store answered with no product for the selected tier — an
    /// unconfigured App Store Connect, or a Simulator without the local
    /// store configuration.
    case productUnavailable
}

/// The tier a study product sells (0082 finding 4). Raw values are the wire
/// vocabulary the desk's ledger CHECK-constrains, so this decodes the
/// provision response directly.
enum StudyTier: String, Codable, Equatable, Sendable {
    case first
    case `repeat`
}

/// What tier selection needs to know: has a study EVER been provisioned on
/// this device (any state past Purchased)?
///
/// `StudyStore` is the shipping answer since WP5 (the Wave 1 retro's swap): a
/// `Study` row is the durable, someday-syncable record (0065), with the
/// vaulted credit covering the settle-to-`start` crash window. WP4's
/// `PersistedStudyCount` UserDefaults stand-in is gone — the latch it was a
/// deliberate temporary exception for is now store-backed, as promised.
@MainActor
protocol StudyPurchaseHistory {
    var hasEverProvisionedStudy: Bool { get }
    /// Called by the settle sequence after the desk provisions, before the
    /// transaction finishes.
    func recordProvisionedStudy()
}
