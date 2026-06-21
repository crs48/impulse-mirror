import SwiftUI
import SwiftData

/// The two-zone reflection screen (0005):
/// - TOP (content layer, opaque): one glanceable trend about this target.
/// - BOTTOM (control layer, glass/material, thumb zone): reason buttons + the
///   always-reachable Open / Never mind actions.
///
/// Non-blocking (0001): Open and Never mind are always one tap away; picking a
/// reason is optional. Both outcomes are logged — "never mind" is first-class.
struct ReflectionView: View {
    let target: Target
    let startedAt: Date
    var surface: String = "appIntent"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        VStack(spacing: 0) {
            contentLayer
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding()
                .background(Color(.systemBackground))

            controlLayer
                .padding()
                .background(Color(.systemBackground))
        }
    }

    // MARK: TOP — data takes precedence

    private var contentLayer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(target.displayName, systemImage: target.sfSymbol)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
            Text(MirrorStats.glance(for: target, in: ctx))
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    // MARK: BOTTOM — controls in the thumb zone

    private var controlLayer: some View {
        VStack(spacing: 14) {
            Theme.prompt("Why are you opening this?")

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Array(reasons.prefix(6))) { reason in
                    Button { proceed(reason: reason) } label: {
                        GlassControl(shape: RoundedRectangle(cornerRadius: Theme.corner)) {
                            Text(reason.label)
                                .font(.system(.callout, design: .rounded).weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: false)
                }
            }

            HStack(spacing: 12) {
                Button { proceed(reason: nil) } label: {
                    Text("Open \(target.displayName)")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                Button { neverMind() } label: {
                    Text("Never mind")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
            }
        }
    }

    // MARK: Outcomes

    /// Onboarding's demo runs the real UI but logs nothing and never leaves the
    /// app (0011) — so the demo doesn't pollute the mirror or deep-link away.
    private var isDemo: Bool { surface == "onboardingDemo" }

    private func proceed(reason: Reason?) {
        log(outcome: Outcome.opened, reason: reason)
        if !isDemo, let url = URL(string: target.urlScheme) {
            ReflectCooldown.stamp(target.id)   // avoid the deep-link re-trigger loop (0013)
            openURL(url) { _ in onFinish() }
        } else {
            onFinish()
        }
    }

    private func neverMind() {
        log(outcome: Outcome.dismissed, reason: nil)
        onFinish()
    }

    private func log(outcome: String, reason: Reason?) {
        guard !isDemo else { return }   // demo never persists
        let attempt = Attempt(
            target: target,
            reasonId: reason?.id,
            reasonLabel: reason?.label,
            canonicalKey: reason?.canonicalKey,
            outcome: outcome,
            startedAt: startedAt,
            secondsToDecide: Date().timeIntervalSince(startedAt),
            surface: surface
        )
        ctx.insert(attempt)
        try? ctx.save()
    }
}
