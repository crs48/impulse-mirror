import SwiftUI

/// The Attention Mirror logo mark: a phone outline with its home bar.
///
/// The artwork is `Assets.xcassets/MirrorMark.imageset`, a vector SVG kept
/// **exactly as design exported it** so a re-export drops in unchanged. Two
/// properties in its `Contents.json` do the work, and both matter:
///
/// - `template-rendering-intent: template` — the mark is drawn as a mask and
///   tinted by whatever `foregroundStyle` is in force. Without it the artwork's
///   own `#1d1d1f` stroke would ship, which is `ink900`: correct by day and
///   invisible against the night ground (0060 phase 5 inverts the ink, and this
///   would be the one thing that did not).
/// - `preserves-vector-representation` — so it stays sharp at any size rather
///   than rasterizing once at the SVG's nominal 330×510.
///
/// **Always size it through this view, never `Image(.mirrorMark)` directly.**
/// The nominal artwork is 330pt tall; a bare, non-resizable use renders it at
/// that size. Here the height is the only knob and the 11:17 aspect follows
/// from it, so the mark cannot be stretched.
///
/// Decorative by default: every site so far places it beside the words
/// "Attention Mirror", where a VoiceOver label would read the name twice. A
/// standalone use needs to add its own `.accessibilityLabel`.
struct MirrorMark: View {
    /// Point height. Defaults to the intercept header's glyph size — the mark's
    /// first home, and the one place its scale was chosen against real text.
    var height: CGFloat = 14

    /// The artwork's own proportions (viewBox 11 × 17), so callers set one
    /// number and never an aspect.
    private static let aspect: CGFloat = 11.0 / 17.0

    var body: some View {
        Image(decorative: "MirrorMark")
            .resizable()
            .scaledToFit()
            .frame(width: height * Self.aspect, height: height)
    }
}
