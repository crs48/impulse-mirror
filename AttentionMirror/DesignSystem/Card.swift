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
