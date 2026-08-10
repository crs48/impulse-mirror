import SwiftUI

/// The app's design tokens (0060). Views name *semantic* tokens only; the
/// private primitives below exist so a colour can never be spent without a
/// meaning attached to it.
///
/// Every token is a light/dark pair (0060 phase 5). Views name semantics, so
/// the whole night palette lives in this file and nothing outside it knows
/// which appearance is showing. No view outside this file and WrappedPalette
/// may name a colour literal.
///
/// The night palette's principles (from design, 2026-07-31): every dark value
/// keeps the warm cast, never a pure black, white, or grey, and shadows
/// disappear, so a card separates from the ground by its lighter tone alone.
///
/// Sand is the deliberate exception (2026-07-31, second pass): it does NOT
/// darken at night. The chip stays `#ECE5D8` in both appearances, so a
/// monogram or a mic disc reads as a lit object on the dark ground rather
/// than a shadow of itself. That is why `onChip` exists — content on sand is
/// always dark ink, never `textPrimary`, which inverts to bone at night and
/// would vanish against it.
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

    private static let night900: UInt = 0x171614   // warm near-black, brown-tinted
    private static let night800: UInt = 0x211F1C   // raised card, no shadow
    private static let bone100: UInt  = 0xF4F1EA   // warm off-white ink
    private static let bone300: UInt  = 0xEBE6DA   // the secondary/tertiary family

    // MARK: Surfaces

    /// The warm ground every canvas screen sits on (was the intercept's
    /// `screenBG`).
    static let surface       = Color(light: paper50, dark: night900)
    /// A raised card on the ground (the home mockup's floating card).
    static let surfaceRaised = Color(light: paper100, dark: night800)
    /// The chip: mic disc, check disc, letter avatars. The same sand in both
    /// appearances, so at night it reads as a lit object on the dark ground.
    static let chip          = Color(light: sand200, dark: sand200)
    /// Content ON a chip. Always dark ink, because the chip never darkens;
    /// `textPrimary` would invert to bone at night and disappear into sand.
    static let onChip        = Color(light: ink900, dark: ink900)

    // MARK: Text

    static let textPrimary   = Color(light: ink900, dark: bone100)
    static let textSecondary = Color(light: ink600, dark: bone300,
                                     lightOpacity: 0.55, darkOpacity: 0.55)
    static let textTertiary  = Color(light: ink600, dark: bone300,
                                     lightOpacity: 0.45, darkOpacity: 0.40)
    /// Text ON the primary capsule. Not `.white`: the capsule is filled with
    /// `textPrimary`, so at night it is a bone capsule and this is the ground.
    static let onInk         = Color(light: paper100, dark: night900)
    static let cursor        = Color(light: ink900, dark: bone100,
                                     lightOpacity: 0.60, darkOpacity: 0.60)
    /// Hairline between rows inside a raised card, and the dot plot's baseline.
    static let divider       = Color(light: ink600, dark: bone300,
                                     lightOpacity: 0.12, darkOpacity: 0.10)

    // MARK: Emphasis (0068)
    //
    // The accent question 0060 called blocking, answered (Ananta, 2026-08-07):
    // there is no accent hue. `Color.accentColor` — system blue with no asset
    // override — was the loudest thing fighting the warm palette, in nine
    // places, and nothing new replaces it. Ink carries ordinary emphasis; sand
    // carries the one standing alert.
    //
    // `noticeFill` is deliberately just `chip`. The paused banner is the same
    // kind of object as the mic disc — a lit sand shape on the ground with dark
    // ink on top — so it takes the same token and the same `onChip` rule, and
    // it does not darken at night for the same reason nothing else sand does.
    //
    // Measured: sand on `paper50` is 1.2:1, so by day this is a soft presence
    // rather than a shout, and `noticeEdge` is what gives the shape its edge.
    // On `night900` it is 14.4:1. If the daytime side proves too quiet on
    // device, the pre-approved fallback is a `sand400` (#D2C098 — 1.7:1 on the
    // ground, 9.4:1 for ink on it) for the LIGHT side only.
    //
    // Sand for large filled areas, ink for small marks: at 9pt a 1.2:1 mark is
    // not a quiet signal, it is an absent one, which is why the unviewed-review
    // dot takes `textPrimary` and not this.

    /// Ordinary emphasis. Was `Color.accentColor` in nine places.
    static let emphasis   = Color(light: ink900, dark: bone100)
    /// The standing-alert surface: the paused banner, and nothing else yet.
    static let noticeFill = chip
    /// Content on `noticeFill`. Sand never darkens, so this never inverts.
    static let onNotice   = onChip
    /// The alert's edge, so sand reads as a shape against the light ground.
    static let noticeEdge = divider

    // MARK: Charts

    /// Chart marks sit on token grounds, so they use token ink, never the
    /// system `.primary`/`.secondary` (which resolve against system white).
    static let chartPrimary  = Color(light: ink900, dark: bone100)
    static let chartMuted    = Color(light: ink600, dark: bone300,
                                     lightOpacity: 0.30, darkOpacity: 0.30)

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

    // MARK: Elevation
    //
    // A card lifts off the ground differently in each appearance: by day a
    // soft shadow under white, by night the lighter `surfaceRaised` tone on
    // its own. Shadows in the dark read as grime, not lift, so there are
    // none. `Card` is the only reader.

    static let cardShadow        = Color(light: ink900, dark: night900,
                                         lightOpacity: 0.06, darkOpacity: 0)
    static let cardShadowRadius: CGFloat = 12
    static let cardShadowY: CGFloat      = 4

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
///
/// 0068 swept the shipping screens onto these tokens. Three categories are
/// deliberately still off-scale, so the omissions read as decisions rather than
/// misses:
///
/// - **`ModelLabView` and `DiagnosticsView`** keep system fonts throughout.
///   They are internal tools, not product surfaces, and dressing a debug table
///   in the app's typeface would make it look like something a user should
///   read.
/// - **Monospaced text stays monospaced** (`.footnote.monospaced()`, the
///   DEBUG writer footer). Alignment is the point; a rounded face would break
///   the columns it exists to keep.
/// - **SF Symbols keep text-style sizing** (`.font(.title3)` on an `Image`).
///   A symbol has no typeface, so `.title3` there is a size, not a font
///   choice, and swapping it would resize the glyph for no gain.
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
    /// Secondary prose: disclosures, footers, the notes under a control.
    /// 0068 — the scale's missing rungs. Their absence is *why* 22 shipping
    /// sites reached for `.footnote` / `.caption2` and rendered SF Pro beside
    /// the app's SF Rounded: a gap in a type scale is a defect generator.
    static let amFootnote = Font.system(.footnote, design: .rounded)
    /// The smallest rung: dense metadata, legends.
    static let amMicro    = Font.system(.caption2, design: .rounded)
}
