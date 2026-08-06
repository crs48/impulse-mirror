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
/// review would be, and Settings — and it is never presented on its own
/// initiative. An app whose subject is compulsive attention has no business
/// interrupting anybody to sell them something; the ask sits where the absence
/// already is, and waits.
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entitlement = EntitlementState.shared
    @State private var priceLabel: String?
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

                    Text("Cancel any time in Settings. A cancelled subscription "
                         + "stops writing new reviews; the ones you have stay on "
                         + "your device.")
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textTertiary)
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
            // The real price, in the reader's own currency, or nothing. A
            // hardcoded "$2.99" is wrong in most of the world and forbidden in
            // some of it.
            priceLabel = (try? await Entitlement.product())??.displayPrice
            await entitlement.refresh()
        }
        .onChange(of: entitlement.isSubscribed) { _, subscribed in
            if subscribed == true { dismiss() }
        }
    }

    private var buyTitle: String {
        if busy { return "One moment…" }
        return priceLabel.map { "Subscribe — \($0) a month" } ?? "Subscribe"
    }

    private func buy() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            // The JWS comes back on success, so the key is provisioned in the
            // same breath as the purchase. Somebody who just paid should not
            // have to wait for Sunday to learn whether it worked.
            if let jws = try await Entitlement.purchase() {
                _ = try? await ProvisionedKey.obtainEntitled(jws: jws)
            }
        } catch {
            problem = "That didn't go through. Nothing was charged."
        }
        await entitlement.refresh()
    }

    /// `AppStore.sync()` is the only thing that belongs behind a Restore button
    /// in StoreKit 2 — `currentEntitlements` already reflects a subscription on
    /// a new device without it. It is here because Apple requires the button,
    /// and because it is the escape hatch when a receipt genuinely needs
    /// refreshing.
    private func restore() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        try? await AppStore.sync()
        await entitlement.refresh()
        if entitlement.isSubscribed == true, let jws = await Entitlement.currentJWS() {
            _ = try? await ProvisionedKey.obtainEntitled(jws: jws)
        } else {
            problem = "We couldn't find a subscription on this Apple Account."
        }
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
