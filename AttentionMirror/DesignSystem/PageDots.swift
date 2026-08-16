import SwiftUI

/// The page indicator for a paged carousel (0072).
///
/// Extracted rather than written twice: the wrapped review has drawn its own
/// row of circles since 0045, and the onboarding carousel is the app's second
/// carousel. Two components would be two answers to "how big is a dot", and
/// the second one always drifts.
///
/// Token ink, not `.primary`/`.secondary` — those resolve against system
/// white, and both carousels sit on token grounds (0060). Hidden from
/// accessibility: the dots restate the page position that VoiceOver already
/// announces when the page changes, so reading them aloud is noise.
struct PageDots: View {
    let count: Int
    let current: Int

    /// Pinned: these are marks, sized as art rather than type, so they do not
    /// scale with Dynamic Type. At an accessibility size both carousels swap
    /// to a plain list and this disappears entirely.
    /// Internal, not private: the onboarding carousel reserves a fixed-height
    /// bar for the dots and the capsule, and it has to size that bar from the
    /// real number rather than a copy of it.
    static let diameter: CGFloat = 7
    private static let spacing: CGFloat = 7

    /// Colour alone marks the current page. The dot was briefly widened into a
    /// stadium, the convention most carousels use, and it was wrong here
    /// (Ananta, 2026-08-16): it made the indicator a feature of the screen when
    /// it should be the quietest thing on it. Ink against ink at 30% is enough
    /// to find without asking to be looked at.
    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(0..<max(count, 0), id: \.self) { index in
                Circle()
                    .fill(index == current ? Tokens.chartPrimary : Tokens.chartMuted)
                    .frame(width: Self.diameter, height: Self.diameter)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
        .accessibilityHidden(true)
    }
}
