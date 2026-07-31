import SwiftUI

/// A scannable section anchor (0060). `.muted` is the home mockup's "Your
/// mirrors" grey; `.strong` is the mirror's dark anchor (the look its List
/// header hack used to fight for).
struct SectionLabel: View {
    enum Tone { case muted, strong }

    let title: String
    var tone: Tone = .muted

    init(_ title: String, tone: Tone = .muted) {
        self.title = title
        self.tone = tone
    }

    var body: some View {
        Text(title)
            .font(.amLabel)
            .foregroundStyle(tone == .muted ? Tokens.textSecondary : Tokens.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
