import SwiftUI
#if canImport(StoreKit)
import StoreKit
#endif

/// Where a non-subscriber meets the ask (0061).
///
/// ## What is being sold, and what is not
///
/// Tracking, intercepting, reflecting, the mirror, the journal and the export
/// are the app, and they stay free — they run entirely on the device and cost
/// nothing to run. The weekly review is the one thing that cannot: it is a call
/// to a model, paid per week, per install, by us. That is the whole basis of
/// the subscription, and this screen says so rather than dressing it up as a
/// tier.
///
/// ## Why it is quiet
///
/// It is reachable from exactly two places — the home card that stands where a
/// review would be, and Settings → Subscription (0069, which also uses the
/// preselection to open it on the *other* plan as "Switch Plan") — and it is
/// never presented on its own initiative. An app whose subject is compulsive
/// attention has no business interrupting anybody to sell them something; the
/// ask sits where the absence already is, and waits.
struct PaywallView: View {
    /// Which plan to open on. Nil means cheapest-first (monthly); Settings
    /// passes the plan the subscriber is *not* on, so "Switch Plan" lands on
    /// the switch rather than on a screen selling what they already have.
    var preselectedProductId: String?

    @Environment(\.dismiss) private var dismiss
    @State private var entitlement = EntitlementState.shared
    /// Cheapest first — monthly, then yearly (`Entitlement.products()`).
    /// Empty until the store answers, or when it has nothing to say.
    @State private var products: [Product] = []
    /// The chosen plan's product id. An id rather than the `Product` itself so
    /// selection survives the products reloading.
    @State private var selectedId: String?
    @State private var busy = false
    /// Copy for the last failure. Never the underlying error — StoreKit's
    /// messages name products and accounts, and none of that helps here.
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.l) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.largeTitle)
                        .foregroundStyle(Tokens.textPrimary)

                    Text("Your week, mirrored")
                        .font(.amDisplay)
                        .foregroundStyle(Tokens.textPrimary)

                    Text("Once a week, everything you reached for and every reason "
                         + "you gave becomes a short piece of writing about your "
                         + "week. It is written by an AI, which costs money to run "
                         + "— that is what the subscription pays for.")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)

                    VStack(alignment: .leading, spacing: Tokens.Space.m) {
                        PaywallPoint(symbol: "iphone",
                                     text: "Everything else stays free, and stays on your device.")
                        PaywallPoint(symbol: "lock",
                                     text: "Only that week's reasons are sent, only when a "
                                         + "review is written, and the provider is told to keep "
                                         + "nothing.")
                        PaywallPoint(symbol: "bell.badge",
                                     text: "You are told when it is ready. Nothing nags you "
                                         + "in between.")
                    }

                    // Both durations, the reader's pick. The same service
                    // either way — one subscription group, so a subscriber can
                    // switch later and Apple treats it as a crossgrade.
                    if !products.isEmpty {
                        VStack(spacing: Tokens.Space.s) {
                            ForEach(products, id: \.id) { product in
                                PlanOption(name: planName(product),
                                           priceLine: priceLine(product),
                                           isSelected: product.id == selectedProduct?.id) {
                                    selectedId = product.id
                                }
                            }
                        }
                    }

                    // Names the real place (0069): cancellation lives in the
                    // App Store's subscription settings, not in this app's
                    // Settings tab — and "in Settings" promised the wrong one.
                    Text("Cancel any time in your App Store subscription "
                         + "settings. A cancelled subscription stops writing "
                         + "new reviews; the ones you have stay on your device.")
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textTertiary)

                    // 3.1.2: an auto-renewable subscription screen must carry
                    // functional links to both, in the binary. The most-cited
                    // subscription rejection there is, and five lines to avoid.
                    HStack(spacing: Tokens.Space.s) {
                        Link("Terms of Use", destination: Legal.terms)
                        Text("·").foregroundStyle(Tokens.textTertiary)
                        Link("Privacy Policy", destination: Legal.privacy)
                    }
                    .font(.amCaption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.gutter)
                .padding(.vertical, Tokens.Space.xl)
            }

            if let problem {
                Text(problem)
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
                    .padding(.horizontal, Tokens.gutter)
                    .padding(.bottom, Tokens.Space.s)
            }

            ActionStack {
                SecondaryAction("Restore a purchase") { Task { await restore() } }
                PrimaryAction(buyTitle) { Task { await buy() } }
            }
        }
        .background(Tokens.surface)
        .task {
            // Real prices, in the reader's own currency, or nothing. A
            // hardcoded "$2.99" is wrong in most of the world and forbidden in
            // some of it.
            products = (try? await Entitlement.products()) ?? []
            if selectedId == nil {
                selectedId = preselectedProductId ?? products.first?.id
            }
            await entitlement.refresh()
        }
        .onChange(of: entitlement.isSubscribed) { _, subscribed in
            if subscribed == true { dismiss() }
        }
    }

    private var selectedProduct: Product? {
        products.first { $0.id == selectedId } ?? products.first
    }

    private var buyTitle: String {
        if busy { return "One Moment…" }
        guard let product = selectedProduct else { return "Subscribe" }
        return "Subscribe — \(product.displayPrice)\(periodSuffix(product))"
    }

    /// "Monthly" / "Yearly", from the period rather than the display name —
    /// both products share the display name "Attention Mirror Pro", because
    /// that is the name of the thing being bought, not of the duration.
    private func planName(_ product: Product) -> String {
        switch product.subscription?.subscriptionPeriod.unit {
        case .month: return "Monthly"
        case .year: return "Yearly"
        default: return product.displayName
        }
    }

    private func priceLine(_ product: Product) -> String {
        product.displayPrice + periodSuffix(product).lowercased()
    }

    private func periodSuffix(_ product: Product) -> String {
        switch product.subscription?.subscriptionPeriod.unit {
        case .month: return " a Month"
        case .year: return " a Year"
        default: return ""
        }
    }

    private func buy() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        // Nothing to sell means the store never answered — an unconfigured
        // App Store Connect, or no network. Retrying the fetch here beats a
        // button that silently does nothing.
        if products.isEmpty {
            products = (try? await Entitlement.products()) ?? []
            if selectedId == nil { selectedId = products.first?.id }
        }
        guard let product = selectedProduct else {
            problem = "The App Store didn't answer. Try again in a moment."
            return
        }
        do {
            // The JWS comes back on success, so the key is provisioned in the
            // same breath as the purchase. Somebody who just paid should not
            // have to wait for Sunday to learn whether it worked.
            if let jws = try await Entitlement.purchase(product) {
                _ = try? await ProvisionedKey.obtainEntitled(jws: jws)
            }
        } catch {
            problem = "That didn't go through. Nothing was charged."
        }
        await entitlement.refresh()
    }

    /// The mechanism moved to `Entitlement.restore()` (0069) so Settings can
    /// offer the same restore in every entitlement state; this wrapper owns
    /// only the busy flag and the copy.
    private func restore() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        let found = await Entitlement.restore()
        await entitlement.refresh()
        if !found {
            problem = "We couldn't find a subscription on this Apple Account."
        }
    }
}

/// One selectable plan. A raised card with a check disc, not a system picker:
/// the choice should read at a glance on the same surface language as the rest
/// of the screen, and there are only ever two of these.
private struct PlanOption: View {
    let name: String
    let priceLine: String
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: Tokens.Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textPrimary)
                    Text(priceLine)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.body)
                    .foregroundStyle(isSelected ? Tokens.textPrimary : Tokens.textTertiary)
            }
            .padding(Tokens.Space.m)
            .background(
                RoundedRectangle(cornerRadius: Tokens.bannerRadius)
                    .fill(Tokens.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.bannerRadius)
                    .strokeBorder(isSelected ? Tokens.textPrimary : Tokens.divider,
                                  lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct PaywallPoint: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Space.m) {
            Image(systemName: symbol)
                .font(.body)
                .frame(width: 24)
                .foregroundStyle(Tokens.textPrimary)
            Text(text)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
        }
    }
}

/// The home card that stands where a review would be (0061).
///
/// Without it a non-subscriber sees nothing at all where the weekly review
/// lives — the row renders only when a review exists, so the feature is
/// invisible rather than unbought, and the absence explains itself to nobody.
/// Deliberately the same shape and the same words as `WeeklyReviewRow`: this is
/// the empty state of that row, not an advertisement wearing its clothes.
struct WeeklyReviewInviteRow: View {
    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(Tokens.textSecondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your week, mirrored")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                Text("A short piece of writing about your week, once a week.")
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textTertiary)
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}
