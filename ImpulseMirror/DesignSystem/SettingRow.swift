import SwiftUI

/// A setting in a card: its name and what it is set to. `AppRow` without the
/// letter chip, for a line that is not an app. Lifted out of `MirrorStyleRow`
/// when the cooldown needed the same line twice more (0094).
struct SettingRow: View {
    let title: String
    var value: String?
    var accessory: AppRow.Accessory = .chevron

    var body: some View {
        // One line where it fits. At large text the value goes underneath,
        // rather than the two of them breaking in the middle of a word.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Space.m) {
                name
                Spacer(minLength: Tokens.Space.s)
                setting
                mark
            }
            HStack(spacing: Tokens.Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    name
                    setting
                }
                Spacer(minLength: Tokens.Space.s)
                mark
            }
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.vertical, Tokens.Space.s)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }

    private var name: some View {
        Text(title)
            .font(.amBody)
            .foregroundStyle(Tokens.textPrimary)
    }

    @ViewBuilder private var setting: some View {
        if let value {
            Text(value)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
        }
    }

    /// The marks `AppRow` draws.
    @ViewBuilder private var mark: some View {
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
}
