import SwiftUI

/// Something the user wrote, and when. One row for every card of quotes: two
/// hand-copied bodies had already shipped once (0087 review), and a styling
/// change landing in one of them would put two quote treatments on one screen.
/// The Overview reads through it too (0094), where the caption also has to say
/// which app.
struct QuoteRow: View {
    let words: String
    let caption: String
    /// All of it, however long? The mirror's three quotes are a glimpse, with
    /// the journal's door under them. The Overview is where the words are read:
    /// it has no such door, and a removed app has no other screen left.
    var isWhole = false

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            Text("\u{201C}\(words)\u{201D}")
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(isWhole ? nil : 3)
            Text(caption)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.Space.m)
        .padding(.vertical, 12)
    }
}
