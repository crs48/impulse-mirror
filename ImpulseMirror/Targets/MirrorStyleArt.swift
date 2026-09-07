import SwiftUI

/// The style picker's preview (0090): a phone, and the one thing that happens
/// on it.
///
/// Deliberately **not** a miniature of the real screen. The first attempt was,
/// and the owner's read of it was "I can't tell if this is how it actually
/// looks or if you're just making a generic mock-up" — at this size a faithful
/// copy is noise, and noise is the one thing a picture on a picker cannot be.
/// So each drawing is reduced to what distinguishes it from the other two:
///
/// - **Standard** — the question as three rounded lines, and the sand disc.
///   The disc is what makes this ours at this size, so it is drawn in
///   `Tokens.chip` like the real one in `TapToSpeakMic` and sized against the
///   rest rather than to scale. Bare: no mic glyph, no capsule under it
///   (Ananta, 2026-09-07 — "the sand is enough"). A glyph at 20pt and a
///   second rounded shape below it were two more things to read in a drawing
///   whose whole job is to be taken in at a glance.
/// - **Minimal** — an empty phone with one notification banner on it.
/// - **Silent** — an empty phone with a null sign in the middle.
///
/// The absence in the third is the point: the three read as a scale before a
/// word is read, which is the whole reason for drawing them.
///
/// A sibling of [`ShortcutStepArt`](../Help/ShortcutStepArt.swift) and built
/// by its rules — drawn rather than shipped as images, everything omitted that
/// is not load-bearing, decorative to VoiceOver — with one deliberate
/// difference. That one pins its colours because it depicts *Shortcuts*; this
/// depicts **our** screens, so it is drawn in `Tokens` and follows the
/// appearance like everything else.
struct MirrorStyleArt: View {
    let style: MirrorStyle

    /// Sized in points, one of the few places 0060 sanctions it: this is a
    /// drawing of a phone, and a phone has proportions. 1:2 rather than the
    /// squarer first draft, which read as a card (Ananta) — a real handset is
    /// nearer 1:2.17, and the last of that is given back to the corner radius
    /// so the shape still sits comfortably above the chips.
    static let width: CGFloat = 120
    static let height: CGFloat = 240

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Tokens.surface)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Tokens.textPrimary, lineWidth: Tokens.outlineWidth)
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
        }
        .frame(width: Self.width, height: Self.height)
        // Decorative: the chip names the style and the sentence under it says
        // what happens. VoiceOver walking a pretend phone would be four stops
        // saying nothing.
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 6) {
            speaker
            switch style {
            case .screen:
                line(0.88)
                line(0.72)
                line(0.42)
                // Below centre, not on it (Ananta, 2026-09-07): the real
                // screen's mic sits low, over the actions, and a disc centred
                // between the question and the floor read as floating.
                Spacer(minLength: 0)
                Spacer(minLength: 0)
                disc
                Spacer(minLength: 0)
            case .notification:
                banner
                Spacer(minLength: 0)
            case .count:
                Spacer(minLength: 0)
                nothing
                Spacer(minLength: 0)
            }
        }
    }

    /// The earpiece slot. Cheap, and it is what makes the rounded rectangle
    /// read as a phone rather than a card.
    private var speaker: some View {
        Capsule()
            .fill(Tokens.textTertiary)
            .frame(width: 26, height: 3)
            .padding(.bottom, 6)
    }

    /// The content width, which is a constant: this drawing is sized in
    /// points on purpose, so a `GeometryReader` to read it back was three
    /// extra layout passes to recover a number already written above.
    private static let contentWidth: CGFloat = width - 20

    /// A line of the question.
    private func line(_ fraction: CGFloat) -> some View {
        Capsule()
            .fill(Tokens.textPrimary)
            .frame(width: Self.contentWidth * fraction, height: 6)
            // Leading, explicitly: the `GeometryReader` this replaced put its
            // child at `.topLeading`, and the enclosing `VStack` centres. The
            // goldens caught the three question lines centring themselves like
            // a poem the moment the reader went.
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The reflection screen's hero, reduced to its silhouette: at this size
    /// the sand circle is already unmistakable, and the mic inside it was
    /// detail nobody reads.
    private var disc: some View {
        Circle()
            .fill(Tokens.chip)
            .frame(width: 46, height: 46)
    }

    private var banner: some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Tokens.textPrimary)
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(Tokens.textPrimary).frame(width: 34, height: 4)
                Capsule().fill(Tokens.textTertiary).frame(height: 4)
            }
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Tokens.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Tokens.textPrimary, lineWidth: Tokens.outlineWidth)
        )
    }

    private var nothing: some View {
        Image(systemName: "nosign")
            .font(.system(size: 34, weight: .light))
            .foregroundStyle(Tokens.textTertiary)
    }
}

#if DEBUG
#Preview("Mirror style art") {
    HStack(spacing: 16) {
        ForEach(MirrorStyle.allCases, id: \.self) { style in
            VStack(spacing: 8) {
                MirrorStyleArt(style: style)
                Text(style.label).font(.amCaption)
            }
        }
    }
    .padding()
    .background(Tokens.surface)
}
#endif
