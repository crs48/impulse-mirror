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
    private static let diameter: CGFloat = 7
    private static let spacing: CGFloat = 7

    /// The current page's dot is drawn as a stadium rather than a circle.
    /// Colour alone carries at a glance but not at a distance, and a widened
    /// mark is the convention readers already know from every other carousel.
    private static let currentWidth: CGFloat = 18

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(0..<max(count, 0), id: \.self) { index in
                let isCurrent = index == current
                Capsule()
                    .fill(isCurrent ? Tokens.chartPrimary : Tokens.chartMuted)
                    .frame(width: isCurrent ? Self.currentWidth : Self.diameter,
                           height: Self.diameter)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
        .accessibilityHidden(true)
    }
}
