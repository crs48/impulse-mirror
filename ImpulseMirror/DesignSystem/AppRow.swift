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
    /// changing once, by an act of the user, and the still copy in `beside`
    /// keeps it to a crossfade.)
    ///
    /// Carries the transition AND the transaction it runs in: the two are
    /// the same decision, and split apart is how a transition ends up armed
    /// by something that never meant to arm it.
    var rollsDetail = false

    /// The least width in which a name and its detail share a line: a name like
    /// "Instagram" beside a detail like "14 today" (0094). With less, on a small
    /// phone or with large text, the detail goes under the name, where neither has
    /// to be broken up.
    ///
    /// Asked of the row and not of its two texts, so the rows of a card all do the
    /// same, and none of them changes its shape while its count does.
    @ScaledMetric(relativeTo: .body) private var sharedLine: CGFloat = 164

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
            words
                .frame(maxWidth: .infinity, alignment: .leading)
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

    private var words: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Space.m) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                if let detailSymbol { glyph(detailSymbol) } else if let detail { beside(detail) }
            }
            .frame(idealWidth: sharedLine)
            VStack(alignment: .leading, spacing: 2) {
                title
                if let detailSymbol { glyph(detailSymbol) } else if let detail { text(detail) }
            }
        }
    }

    private var title: some View {
        Text(name)
            .font(.amBody)
            .foregroundStyle(Tokens.textPrimary)
    }

    /// "14 today", on one line and never cut, whatever the name beside it wants: a
    /// typed one runs to fifty characters, and wraps in the rest of the row (0094).
    ///
    /// The width is that of a copy that keeps still. A text that rolls asks for much
    /// more than it needs, and the name paid for it (2026-09-08): it was squeezed to
    /// one character per line, the row grew to several times its height, and the
    /// rest of the card was pushed down the screen. That was the launch jump.
    private func beside(_ detail: String) -> some View {
        text(detail)
            .hidden()
            .overlay(alignment: .topTrailing) {
                text(detail)
                    .fixedSize()
                    // 0073: the home's day counts roll rather than pop as the
                    // strip moves. On this Text ONLY: on the whole row it
                    // glyph-rolled the app name too.
                    .contentTransition(rollsDetail ? .numericText() : .identity)
                    // The transaction it rolls in, on the same Text as the
                    // transition (2026-09-08). A swipe writes the day through a
                    // scroll binding, outside any animation, so without this the
                    // roll fires only for the toolbar's "Today" and the VoiceOver
                    // actions, which animate explicitly. It lived on the whole
                    // mirrors card in `HomeScroll` until then; here it can reach
                    // nothing but the count.
                    .animation(rollsDetail ? .easeInOut(duration: 0.18) : nil, value: detail)
            }
            .lineLimit(1)
            .fixedSize()
    }

    private func text(_ detail: String) -> some View {
        Text(detail)
            .font(.amBody)
            .foregroundStyle(Tokens.textSecondary)
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.amBody)
            .foregroundStyle(Tokens.textSecondary)
            .accessibilityLabel(detailSymbolLabel ?? "")
    }
}
