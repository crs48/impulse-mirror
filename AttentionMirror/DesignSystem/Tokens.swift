import SwiftUI

/// The app's design tokens (0060). Views name *semantic* tokens only; the
/// private primitives below exist so a colour can never be spent without a
/// meaning attached to it.
///
/// Dark-readiness, not dark mode (0060 phase 0): every token dark mode will
/// need exists here already, but each is backed by a plain light value. When
/// the night palette is chosen (phase 5), the backings swap to light/dark
/// pairs inside this file and nothing outside it changes. Until then, no view
/// outside this file and WrappedPalette may name a colour literal.
///
/// The wrapped review is deliberately exempt: its five gradients are a
/// once-a-week costume (0045), pinned to dark on purpose. Do not fold
/// `WrappedPalette` into this file.
enum Tokens {

    // MARK: Primitives (private, never referenced by a view)

    private static let paper50: UInt  = 0xFBFAF7   // warm off-white ground
    private static let paper100: UInt = 0xFFFFFF   // raised card
    private static let sand200: UInt  = 0xECE5D8   // mic disc, avatar chip
    private static let ink900: UInt   = 0x1D1D1F   // near-black ink
    private static let ink600: UInt   = 0x3C3C43   // system label grey, pre-opacity

    // MARK: Surfaces

    /// The warm paper ground every canvas screen sits on (was the intercept's
    /// `screenBG`).
    static let surface       = Color(hex: paper50)
    /// A raised card on the ground (the home mockup's floating white card).
    static let surfaceRaised = Color(hex: paper100)
    /// The sand chip: mic disc, check disc, letter avatars.
    static let chip          = Color(hex: sand200)

    // MARK: Text

    static let textPrimary   = Color(hex: ink900)
    static let textSecondary = Color(hex: ink600, opacity: 0.55)
    static let textTertiary  = Color(hex: ink600, opacity: 0.45)
    /// Text ON the ink capsule. Not `.white`: in dark mode the capsule
    /// inverts to bone and this becomes near-black (phase 5).
    static let onInk         = Color(hex: paper100)
    static let cursor        = Color(hex: ink900, opacity: 0.60)
    /// Hairline between rows inside a raised card.
    static let divider       = Color(hex: ink600, opacity: 0.12)

    // MARK: Charts

    /// Chart marks sit on token grounds, so they use token ink, never the
    /// system `.primary`/`.secondary` (which resolve against system white).
    static let chartPrimary  = Color(hex: ink900)
    static let chartMuted    = Color(hex: ink600, opacity: 0.30)

    // MARK: Layout

    /// Side margin on canvas screens (Claude-style; lines the ✕ up with the
    /// status bar).
    static let gutter: CGFloat          = 16
    /// The raised card's corner radius (home mockup).
    static let cardRadius: CGFloat      = 20
    /// Banner-style inset cards (the paused banner's existing radius).
    static let bannerRadius: CGFloat    = 16
    /// The primary action capsule's height; the ActionStack invariant
    /// depends on this never varying per screen.
    static let primaryHeight: CGFloat   = 50
    /// Secondary (ghost) action height, also the minimum tap target.
    static let secondaryHeight: CGFloat = 44
    /// A card row's height (AppRow).
    static let rowHeight: CGFloat = 60
    /// Where a card's hairline starts, so it clears the avatar chip
    /// (16 leading + 44 chip + 16 spacing).
    static let rowDividerInset: CGFloat = 76

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat  = 8
        static let m: CGFloat  = 16
        static let l: CGFloat  = 24
        static let xl: CGFloat = 34
    }
}

extension View {
    /// Utility screens inherit the ground and nothing else (0060 phase 4):
    /// the system Form/List structure stays — those screens SHOULD look like
    /// system screens — but the grouped grey swaps for the paper the rest of
    /// the app sits on.
    func utilityGround() -> some View {
        scrollContentBackground(.hidden)
            .background(Tokens.surface.ignoresSafeArea())
    }
}

/// The type scale (0060), in text styles so Dynamic Type works for free.
/// `.rounded` is the app typeface; fixed point sizes survive only where a
/// design pins them on purpose (the hero mic glyph, the wrapped cards).
extension Font {
    /// The greeting and other screen-opening display text.
    static let amDisplay  = Font.system(.largeTitle, design: .rounded).weight(.bold)
    /// Screen headlines: the intercept prompt, the mirror's opening sentence.
    static let amHeadline = Font.system(.title2, design: .rounded).weight(.semibold)
    /// Prose and the reflection editor.
    static let amBody     = Font.system(.body, design: .rounded)
    /// Action button labels.
    static let amAction   = Font.system(.callout, design: .rounded).weight(.semibold)
    /// Section labels and the header wordmark.
    static let amLabel    = Font.system(.subheadline, design: .rounded).weight(.semibold)
    /// Axis labels, timestamps, footnotes.
    static let amCaption  = Font.system(.caption, design: .rounded)
}
