import SwiftUI

/// A 60-second mindful breather, **inline in the chat** (0020) — so taking a pause
/// keeps you in the conversation instead of a separate full-screen detour. Reuses
/// the calm countdown ring from `SitWithTimer` (0005); both finishing and tapping
/// "Never mind" call `onEnd`, after which the assistant follows up with the options.
struct BreatherCard: View {
    var onEnd: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("A 60-second breather")
                .font(.system(.subheadline, design: .rounded).weight(.medium))
                .foregroundStyle(.secondary)
            SitWithTimer(onDone: onEnd, onBail: onEnd)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 14)
        .background(Color.platformSecondaryBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
