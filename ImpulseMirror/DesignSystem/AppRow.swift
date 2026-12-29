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
    var accessory: Accessory = .chevron
    /// Does the detail ROLL when it changes, or just change? (2026-09-08.)
    ///
    /// Off by default, because rolling is only right where the detail is a
    /// number and the change is the user moving between two days — the
    /// home's day strip, and nowhere else. The styles list shows a word here
    /// ("Standard" → "Minimal"), and glyph-rolling prose is an artifact this
    /// row has already had removed once. (The home's own paused rows do swap
    /// their count for the word "Paused" under a `true`; that is one line
    /// changing once, by an act of the user, and the width rule below keeps
    /// it to a crossfade.)
    ///
    /// Carries the transition AND the transaction it runs in: the two are
    /// the same decision, and split apart is how a transition ends up armed
    /// by something that never meant to arm it.
    var rollsDetail = false

    /// What the detail can count on, whatever the name wants (0094). A mirror's
    /// name used to come from the catalog. A typed one runs to fifty characters,
    /// and "what is left" of the row was then a sliver of the count.
    @ScaledMetric(relativeTo: .body) private var detailFloor: CGFloat = 76

    /// At the accessibility sizes there is no such floor to give: the detail goes
    /// under the name instead, where "5 today" is not cut to "5…" (0094).
    @Environment(\.dynamicTypeSize) private var typeSize
    private var stacks: Bool { typeSize.isAccessibilitySize }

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
                .withDetailBelow(stacks && detailSymbol == nil ? detail : nil)
                // The name gets the width it needs first, and the detail
                // takes what is left (2026-09-08). Without this the two
                // negotiate as equals, so anything that momentarily makes the
                // detail claim a lot of width starves the name — and an
                // animating `.numericText()` is exactly that. The result was
                // a name squeezed to one character per line, a row grown
                // several times its height, and the rest of the card pushed
                // down the screen: the launch jump, and it is a Text laid out
                // at a width nothing here ever intended to give it. A row
                // whose name genuinely does not fit is a wrap; a row mid-roll
                // is not that, and this is the line that tells them apart.
                .layoutPriority(1)
            Spacer(minLength: Tokens.Space.s)
            if let detailSymbol {
                Image(systemName: detailSymbol)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .accessibilityLabel(detailSymbolLabel ?? "")
            } else if let detail, !stacks {
                Text(detail)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    // "14 today" is one line or it is wrong. It never needed
                    // saying while the name and the detail split the width
                    // evenly; it needs saying now that the name takes its
                    // share first, and it is the other half of never seeing
                    // this text stacked a letter at a time.
                    .lineLimit(1)
                    // 0073 — the home's day counts roll rather than pop as
                    // the strip moves. On this Text ONLY: on the whole row
                    // it glyph-rolled the app name too.
                    .contentTransition(rollsDetail ? .numericText() : .identity)
                    // The transaction it rolls in, on the same Text as the
                    // transition (2026-09-08). A swipe writes the day through
                    // a scroll binding, outside any animation, so without
                    // this the roll fires only for the toolbar's "Today" and
                    // the VoiceOver actions, which animate explicitly. It
                    // lived on the whole mirrors card in `HomeScroll` until
                    // this pass; here it can reach nothing but the count.
                    .animation(rollsDetail ? .easeInOut(duration: 0.18) : nil,
                               value: detail)
                    .frame(minWidth: detailFloor, alignment: .trailing)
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
        // Exactly what the 44pt chip leaves of the row, so it only shows where the
        // text is taller than the chip: a long typed name, or large type (0094).
        .padding(.vertical, Tokens.Space.s)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}

private extension View {
    @ViewBuilder
    func withDetailBelow(_ detail: String?) -> some View {
        if let detail {
            VStack(alignment: .leading, spacing: 2) {
                self
                Text(detail)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
            }
        } else {
            self
        }
    }
}
