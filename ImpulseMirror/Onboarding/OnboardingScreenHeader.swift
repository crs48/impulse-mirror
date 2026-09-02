import SwiftUI

/// The header on a bar-less onboarding step (0072): a title, and a line under
/// it saying what the screen wants.
///
/// Extracted because the picker and the Shortcuts guide are **siblings** and
/// were drifting apart while looking like they matched: the same title font
/// and the same subtitle font, but 24pt to the content on one and 34 on the
/// other. Nobody names that difference; everybody feels it as one screen being
/// tighter than the one before it (Ananta, 2026-08-16 — "something about the
/// layout feels unpolished").
///
/// Two rules it exists to hold:
///
/// - **Title Case in the title.** The app's rule, documented on
///   `PrimaryAction`: navigation titles and capsule titles are Title Case with
///   short articles and prepositions left lowercase. These two screens have no
///   navigation bar, so their title *is* the navigation title — and one of them
///   was written in sentence case, which read as a different app's screen.
/// - **One rhythm.** `Space.s` under the title, `Space.xl` under the block.
///   The gap below is deliberately the larger of the two: the title and its
///   line are one thought, and the content is the next.
struct OnboardingScreenHeader: View {
    let title: String
    /// A `Text`, not a `String`, so a subtitle can carry an inline emphasis
    /// (0078: "about a minute"). Plain-string callers use the convenience
    /// init below and notice nothing.
    let subtitle: Text

    init(title: String, subtitle: Text) {
        self.title = title
        self.subtitle = subtitle
    }

    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: Text(subtitle))
    }

    /// The step to leave under the whole block, exposed so a caller lays its
    /// content out with `.padding(.top, OnboardingScreenHeader.toContent)`
    /// rather than picking a step that looks about right.
    static let toContent: CGFloat = Tokens.Space.xl

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Text(title)
                .font(.amHeadline)
                .foregroundStyle(Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            subtitle
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // One utterance. Read as two elements, VoiceOver stops between a title
        // and the sentence explaining it, which is a stop for no reason.
        .accessibilityElement(children: .combine)
    }
}
