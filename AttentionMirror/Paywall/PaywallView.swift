import SwiftUI

/// Value-first paywall (0006): surfaced from the user's own mirror, honest and
/// non-coercive. RevenueCat/StoreKit is deferred — the "purchase" here just flips
/// the local entitlement so the gated experience is testable in the prototype.
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var ent = Entitlements.shared

    private let plans = [
        ("Monthly", "$4.99/mo", false),
        ("Annual", "$29.99/yr · save ~50%", true),
        ("Lifetime", "$79 once", false),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 44))
                    Text("See your full mirror")
                        .font(.system(.title, design: .rounded).weight(.bold))
                    Text("Your trends, your patterns, custom reasons — no judgment, all on your device.")
                        .font(.system(.callout, design: .rounded))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)

                VStack(spacing: 10) {
                    ForEach(plans, id: \.0) { name, price, featured in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(name).font(.headline)
                                Text(price).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if featured {
                                Text("Best value").font(.caption.bold())
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                        }
                        .padding()
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            if featured {
                                RoundedRectangle(cornerRadius: 14).stroke(Color.primary, lineWidth: 2)
                            }
                        }
                    }
                }
                .padding(.horizontal)

                Spacer()

                Button {
                    ent.simulatePurchase()
                    dismiss()
                } label: {
                    Text("Start 7-day free trial")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal)

                Text("Prototype: no real charge. Real billing (RevenueCat) is deferred.")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .padding(.bottom, 8)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                }
            }
        }
    }
}

/// A compact CTA shown where Pro features are gated.
struct PaywallCTA: View {
    @State private var showing = false
    var headline = "See your full mirror"
    var body: some View {
        Button { showing = true } label: {
            VStack(spacing: 6) {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                Text(headline).font(.system(.headline, design: .rounded))
                Text("Unlock with Pro").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) { PaywallView() }
    }
}
