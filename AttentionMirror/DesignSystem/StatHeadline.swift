import SwiftUI

/// The sentence-shaped stat (0060): "You reached for your apps 23 times
/// today." A sentence rather than a labelled figure, so nothing has to
/// explain what the number counts — the voice the mirror and the intercept
/// already speak, generalized.
///
/// 0067 — `value` is the figure the sentence is about, when there is one.
/// Supplied separately because the sentence is prose: `.numericText` needs the
/// *value* to know which way the digits should travel, and the string cannot
/// tell it. Without it the day's central number blinked from N to N+1, which
/// reads as a redraw rather than as the app answering.
struct StatHeadline: View {
    let text: String
    var value: Int?

    init(_ text: String, value: Int? = nil) {
        self.text = text
        self.value = value
    }

    var body: some View {
        Text(text)
            .font(.amHeadline)
            .monospacedDigit()                     // no column jitter mid-roll
            .contentTransition(.numericText(value: Double(value ?? 0)))
            .motion(Motion.response, value: value ?? 0)
            .foregroundStyle(Tokens.textPrimary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
