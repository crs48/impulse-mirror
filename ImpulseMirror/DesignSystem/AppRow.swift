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
    /// A glyph in the detail slot (0078): the home marks a mirror that still
    /// needs its Shortcuts walk with a dashed circle rather than the words
    /// "Set up" repeated down the card. Rendered instead of `detail` when
    /// both are given; carries its own VoiceOver label since a glyph says
    /// nothing on its own.
    var detailSymbol: String?
    var detailSymbolLabel: String?
    /// A mark AFTER the detail, rather than instead of it (0090). For a row
    /// whose value is set but not currently in effect: the styles panel's
    /// Minimal mirror on a device with notifications off, which has to keep
    /// saying Minimal (it IS set to Minimal) while showing that the phone is
    /// not doing it.
    ///
    /// Not a re-opening of 0067, which cut a state glyph from beside the
    /// home's detail: there the glyph repeated what the word already said
    /// ("Paused", with a zzz beside it). Here the word and the mark say
    /// different things, and dropping either loses one of them.
    var flagSymbol: String?
    var flagLabel: String?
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
            if let detailSymbol {
                Image(systemName: detailSymbol)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .accessibilityLabel(detailSymbolLabel ?? "")
            } else if let detail {
                Text(detail)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    // 0073 — the home's day counts roll rather than pop as
                    // the strip moves. On this Text ONLY: on the whole row
                    // it glyph-rolled the app name too. Inert on rows whose
                    // detail never changes (the picker).
                    .contentTransition(.numericText())
            }
            if let flagSymbol {
                Image(systemName: flagSymbol)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .accessibilityLabel(flagLabel ?? "")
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
