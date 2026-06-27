import SwiftUI

/// The optional feeling tap at the close of a reflection (0024), **inline in the
/// chat** like `BreatherCard`. One tap marks how you feel (reusing the shared mood
/// palette from `CheckInCatalog`) — captured on the terminal `Attempt` so a later
/// analysis layer can mirror *how you felt* alongside *why you reached*. Always
/// skippable; skip and ignore are first-class signals (0004).
struct FeelingRow: View {
    var onPick: (String) -> Void
    var onSkip: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("How are you feeling right now? (optional)")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 14) {
                ForEach(CheckInCatalog.moodEmojis, id: \.self) { emoji in
                    Button { onPick(emoji) } label: {
                        Text(emoji).font(.title)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Feeling \(emoji)")
                }
            }
            Button("Skip", action: onSkip)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
