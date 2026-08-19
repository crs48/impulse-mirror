import SwiftUI

/// One tracked-app row inside a Card (0060): sand letter-avatar chip, name,
/// and an optional trailing detail ("14 today", or "Paused") with a chevron.
/// The letter chip replaces the old SF-symbol row treatment on canvas screens.
///
/// The detail is the row's whole trailing vocabulary — 0067 tried a state glyph
/// beside it for the per-app pause and cut it: "Paused" already says the state,
/// and the `zzz` only added weight to the row a user is trying to quiet.
struct AppRow: View {
    /// What the row shows on its trailing edge. Was a `showsChevron` Bool
    /// until 0072 needed a third answer for the onboarding picker, where rows
    /// are chosen rather than opened — and where an unselected row must show
    /// nothing at all, so nine identical glyphs do not read as furniture.
    enum Accessory {
        case chevron
        case checkmark
        case none
    }

    let name: String
    var detail: String?
    var accessory: Accessory = .chevron

    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            Text(String(name.prefix(1)).uppercased())
                .font(.amLabel)
                .foregroundStyle(Tokens.onChip)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Tokens.chip)
                )
            Text(name)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
            Spacer(minLength: Tokens.Space.s)
            if let detail {
                Text(detail)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
            }
            switch accessory {
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            case .checkmark:
                Image(systemName: "checkmark")
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
            case .none:
                EmptyView()
            }
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}
