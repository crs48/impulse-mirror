import SwiftUI

/// The inline chat card that finishes the old dead-end "A timer" dialogue branch
/// (0029). When a tree reaches a `harness.arm` module node, this offers to arm a
/// pull-out right in the conversation — the same rope you can set from the stats
/// screen, delivered where the tree actually raises the idea. Styled like
/// `BreatherCard` so it feels native to the thread.
struct HarnessArmCard: View {
    var onSet: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Label("Set a pull-out harness", systemImage: "figure.climbing")
                .font(.system(.subheadline, design: .rounded).weight(.medium))
                .foregroundStyle(.secondary)
            Text("Pick how long, and I'll nudge you to come up for air.")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Not now") { onDismiss() }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                Button("Set a timer") { onSet() }
                    .buttonStyle(.borderedProminent)
            }
            .font(.system(.callout, design: .rounded).weight(.medium))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
