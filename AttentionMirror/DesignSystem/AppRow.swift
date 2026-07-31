import SwiftUI

/// One tracked-app row inside a Card (0060): sand letter-avatar chip, name,
/// and an optional trailing detail ("14 today") with a chevron. The letter
/// chip replaces the old SF-symbol row treatment on canvas screens.
struct AppRow: View {
    let name: String
    var detail: String?
    var showsChevron = true

    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            Text(String(name.prefix(1)).uppercased())
                .font(.amLabel)
                .foregroundStyle(Tokens.textPrimary)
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
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}

extension Tokens {
    /// AppRow's height; also the divider inset that starts the hairline past
    /// the avatar chip (16 leading + 44 chip + 16 spacing).
    static let rowHeight: CGFloat = 60
    static let rowDividerInset: CGFloat = 76
}
