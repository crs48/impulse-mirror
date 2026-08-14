import SwiftUI

/// The Subscription section of Settings (0069).
///
/// Once somebody had paid, the app never mentioned their subscription again —
/// no plan, no renewal date, no way to switch, cancel, restore, or ask for a
/// refund. Every routine question was an email to hello@. This section answers
/// them in place, and hands the dangerous verbs to Apple's own sheets rather
/// than reimplementing any of them.
///
/// Reads `EntitlementState.snapshot`, the plain-Swift picture — no StoreKit
/// types reach this file. The phases that matter most are the two the app
/// previously could not even represent: a grace period (still entitled, card
/// declined, fixable in thirty seconds if told) and billing retry (entitlement
/// paused, may come back without a repurchase).
///
/// Platform note: `manageSubscriptionsSheet` and `refundRequestSheet` are
/// iOS-only, and the Mac target compiles this file. The Mac rows link to
/// Apple's subscriptions page on the web instead — the same place the sheet
/// goes, one hop longer.
struct SubscriptionSettingsSection: View {
    @State private var entitlement = EntitlementState.shared
    @State private var showPaywall = false
    /// What the paywall opens on. Set by Switch Plan to the *other* product.
    @State private var paywallPreselect: String?
    @State private var restoring = false
    @State private var restoreProblem: String?
    #if os(iOS)
    @State private var managing = false
    @State private var refunding = false
    #endif

    var body: some View {
        Section {
            statusRow
                // The one always-present row hosts the refresh and the paywall
                // sheet: modifiers directly on a `Section` can fall outside
                // what a `Form` recognises as its rows.
                .task { await entitlement.refresh() }
                .sheet(isPresented: $showPaywall, onDismiss: { paywallPreselect = nil }) {
                    PaywallView(preselectedProductId: paywallPreselect)
                }

            if let snap = entitlement.snapshot, snap.isEntitled {
                manageRow
                switchRow(snap)
                #if os(iOS)
                refundRow(snap)
                #endif
            } else if entitlement.isSubscribed == false {
                Button {
                    paywallPreselect = nil
                    showPaywall = true
                } label: {
                    Label("Subscribe", systemImage: "sparkles.rectangle.stack")
                }
            }

            // Reachable in every state, including the nil where StoreKit has
            // not answered yet — a returning subscriber on a fresh install is
            // exactly the person standing in that state (3.1.1).
            Button {
                Task { await restore() }
            } label: {
                Label(restoring ? "Restoring…" : "Restore a Purchase",
                      systemImage: "arrow.clockwise")
            }
            .disabled(restoring)

            if let restoreProblem {
                Text(restoreProblem)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
        } header: {
            Text("Subscription")
        } footer: {
            // D1, said once, where it belongs: the desk mints one key per
            // subscription per week and stores only its hash, so it cannot
            // re-emit one for a second device (0069).
            if entitlement.snapshot?.isEntitled == true {
                Text("Your weekly review is written on one device each week.")
            }
        }
    }

    // MARK: - Rows

    /// Plan, price, and the date the current phase points at. In the `nil`
    /// state this is a quiet placeholder rather than nothing, so the section
    /// never renders as a bare Restore button with no explanation.
    @ViewBuilder
    private var statusRow: some View {
        if let snap = entitlement.snapshot {
            VStack(alignment: .leading, spacing: 2) {
                Text("Attention Mirror Pro — \(snap.planName)")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Text(Self.statusLine(snap))
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
        } else if entitlement.isSubscribed == nil {
            Text("Checking your subscription…")
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your week, mirrored")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Text("A short piece of writing about your week, once a week. "
                     + "Part of the subscription; everything else stays free.")
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var manageRow: some View {
        #if os(iOS)
        Button {
            managing = true
        } label: {
            Label("Manage Subscription", systemImage: "creditcard")
        }
        .manageSubscriptionsSheet(isPresented: $managing)
        #else
        Link(destination: Legal.manageSubscriptions) {
            Label("Manage Subscription", systemImage: "creditcard")
        }
        #endif
    }

    private func switchRow(_ snap: SubscriptionSnapshot) -> some View {
        let toYearly = snap.productId == Entitlement.monthlyProductId
        return Button {
            paywallPreselect = toYearly ? Entitlement.yearlyProductId
                                        : Entitlement.monthlyProductId
            showPaywall = true
        } label: {
            Label(toYearly ? "Switch to Yearly" : "Switch to Monthly",
                  systemImage: "arrow.triangle.2.circlepath")
        }
    }

    #if os(iOS)
    /// Quiet on purpose: Apple's Manage Subscriptions offers the same thing
    /// one tap further away, so hiding it here would protect nothing — it
    /// would only make the person who wants it email instead.
    @ViewBuilder
    private func refundRow(_ snap: SubscriptionSnapshot) -> some View {
        if let transactionId = snap.transactionId {
            Button {
                refunding = true
            } label: {
                Label("Request a Refund", systemImage: "arrow.uturn.backward")
            }
            .refundRequestSheet(for: transactionId, isPresented: $refunding)
        }
    }
    #endif

    // MARK: - Copy

    /// One sentence per phase. Pure, so `SubscriptionStatusTests` can pin every
    /// case with a constructed snapshot — which is the point of the snapshot
    /// being a plain struct.
    static func statusLine(_ snap: SubscriptionSnapshot) -> String {
        let price = snap.price.map { "\($0) · " } ?? ""
        let day = snap.until?.formatted(date: .abbreviated, time: .omitted)
        switch snap.phase {
        case .subscribed:
            return price + (day.map { "renews \($0)" } ?? "renews automatically")
        case .cancelled:
            return day.map {
                "Ends \($0). Reviews stop then; the ones you have stay on your device."
            } ?? "Ends at the close of the paid period."
        case .gracePeriod:
            return "Your payment didn't go through. Reviews keep working"
                + (day.map { " until \($0)" } ?? "")
                + " while Apple retries — check your payment method in the App Store."
        case .billingRetry:
            return "Your payment didn't go through, so reviews are paused. "
                + "Updating your payment method in the App Store brings them back."
        case .expired:
            return day.map { "Ended \($0)." } ?? "Ended."
        case .revoked:
            return "This subscription was refunded."
        }
    }

    private func restore() async {
        guard !restoring else { return }
        restoring = true
        restoreProblem = nil
        defer { restoring = false }
        let found = await Entitlement.restore()
        await entitlement.refresh()
        if !found {
            restoreProblem = "We couldn't find a subscription on this Apple Account."
        }
    }
}
