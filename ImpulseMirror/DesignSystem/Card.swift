import SwiftUI

/// A raised card on the paper ground (0060): the home mockup's floating
/// white group. Rows manage their own insets; the card supplies only the
/// surface and the corner. Put `CardDivider` between rows.
struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(
                RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous)
                    .fill(Tokens.surfaceRaised)
            )
            .clipShape(RoundedRectangle(cornerRadius: Tokens.cardRadius, style: .continuous))
            // Elevation, per appearance (0060 phase 5): a soft shadow under the
            // white card by day, and nothing at night, where the lighter card
            // tone does the separating on its own. The token carries zero
            // opacity in dark, so this stays one expression rather than a
            // branch on colorScheme. After the clip, or the clip eats it.
            .shadow(color: Tokens.cardShadow,
                    radius: Tokens.cardShadowRadius,
                    y: Tokens.cardShadowY)
    }
}

/// The hairline between card rows. `inset` pushes the line's leading edge in
/// (past an avatar chip, per the mockup) while the trailing edge runs to the
/// card's edge.
struct CardDivider: View {
    var inset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(Tokens.divider)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

/// A card's last row when it leads somewhere: "See all entries for Reddit".
/// Accent ink, because it sits under rows of plain text and nothing else about
/// it says it can be tapped.
struct CardDoor: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.amBody)
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.Space.m)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
