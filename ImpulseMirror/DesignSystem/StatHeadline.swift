import SwiftUI

/// The sentence-shaped stat (0060): "You reached for your apps 23 times
/// today." A sentence rather than a labelled figure, so nothing has to
/// explain what the number counts — the voice the mirror and the intercept
/// already speak, generalized.
struct StatHeadline: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.amHeadline)
            .foregroundStyle(Tokens.textPrimary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
