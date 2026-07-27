import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The ink-and-sand design tokens (0053): the intercept's warm palette, generalized
/// app-wide as adaptive semantic colors. iOS defaults carry the structure (Dynamic
/// Type, List/Form, system controls); these tokens carry the vibe. Every color,
/// radius, and shared style comes from this file — hex literals belong here and
/// nowhere else (the wrapped card gradients are the one sanctioned exception).

extension Color {
    /// Trait-adaptive color from two hex literals, one per appearance. sRGB.
    init(light: UInt, dark: UInt,
         lightOpacity: Double = 1, darkOpacity: Double = 1) {
        #if os(iOS)
        self.init(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark, opacity: darkOpacity))
                : UIColor(Color(hex: light, opacity: lightOpacity))
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(Color(hex: dark, opacity: darkOpacity))
                : NSColor(Color(hex: light, opacity: lightOpacity))
        })
        #endif
    }

    // The palette. Warm in both modes: the dark values are warm near-blacks
    // (8–14% lightness band), never pure black.
    //
    // Contrast (WCAG relative-luminance ratios, computed on the composited value):
    //   ink on canvas          16.1:1 light / 15.9:1 dark   (AAA)
    //   canvas-on-ink buttons  16.1:1 light / 15.9:1 dark   (AAA)
    //   inkSecondary on canvas ~3.0:1 light                 (muted by design; in the
    //     neighborhood of the system's own secondaryLabel ≈3.3:1 on white — used for
    //     supporting labels only, never primary content. Flagged in 0053 validation.)
    //   glow on canvas         ~3.2:1                       (fills and large glyphs
    //     only, never body text)

    /// Screen background. The intercept's warm off-white; warm near-black in dark.
    static let canvas = Color(light: 0xFBFAF7, dark: 0x171512)
    /// Elevated surfaces: list rows, cards, sheets.
    static let card = Color(light: 0xFFFFFF, dark: 0x211E1A)
    /// Soft warm fill: mic discs, chips, tip cards.
    static let sand = Color(light: 0xECE5D8, dark: 0x2E2A24)
    /// Primary content and the app-wide tint. Ink in light, warm cream in dark —
    /// ink *is* the accent (0053): links and prominent controls carry it, so
    /// nothing competes with content.
    static let ink = Color(light: 0x1D1D1F, dark: 0xF2EFE9)
    /// Supporting labels ("Listening…", timestamps, the wordmark).
    static let inkSecondary = Color(light: 0x3C3C43, dark: 0xEBE6DC,
                                    lightOpacity: 0.55, darkOpacity: 0.60)
    /// Placeholders and the faintest hints.
    static let inkTertiary = Color(light: 0x3C3C43, dark: 0xEBE6DC,
                                   lightOpacity: 0.45, darkOpacity: 0.45)
    /// Rare warm emphasis (the unviewed-week dot, the paused banner). One glow,
    /// used sparingly, so warmth peeks through without becoming a second accent.
    /// Never body text on canvas (~3.2:1).
    static let glow = Color(light: 0xC77A3A, dark: 0xE09454)
    /// The 0.5pt edge on drawn cards. White-on-warm-canvas separates too softly
    /// on its own (Settings leans on cool grey for this); in dark mode the
    /// hairline does all the separating, since shadows vanish on near-black.
    static let hairline = Color(light: 0x1D1D1F, dark: 0xF2EFE9,
                                lightOpacity: 0.08, darkOpacity: 0.08)
}

/// The spacing scale. `gutter` is the load-bearing one: the screen side margin
/// (lines the intercept's ✕ up with the status bar).
enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let gutter: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 34
}

/// The corner-radius scale. Continuous style at every use site.
enum Radius {
    static let chip: CGFloat = 12
    static let card: CGFloat = 16
    static let sheetCard: CGFloat = 20
    static let wrapped: CGFloat = 24
    /// Marquee cards (the home mirrors card): rounder than utility chrome,
    /// Health/Journal-cousin rather than Settings.
    static let hero: CGFloat = 24
}

/// Primary action: the full-width solid ink capsule (label flips to canvas, so
/// dark mode reads as dark text on cream). Flat fill, no shadow — style spec.
struct InkCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Color.canvas)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Capsule().fill(Color.ink))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Secondary action: the ghost — no fill, muted label, full-width tap target.
struct GhostButtonStyle: ButtonStyle {
    var height: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.callout, design: .rounded))
            .foregroundStyle(Color.inkSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == InkCapsuleButtonStyle {
    static var inkCapsule: InkCapsuleButtonStyle { InkCapsuleButtonStyle() }
}

extension ButtonStyle where Self == GhostButtonStyle {
    static var ghost: GhostButtonStyle { GhostButtonStyle() }
    static func ghost(height: CGFloat) -> GhostButtonStyle { GhostButtonStyle(height: height) }
}

extension View {
    /// Warm ink-and-sand chrome for a List/Form screen: canvas behind the scroll
    /// content, ink as the control tint. Rows opt into `Color.card` themselves.
    func warmScreen() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Color.canvas.ignoresSafeArea())
            .tint(Color.ink)
    }

    /// A drawn card on the warm canvas: fill, hairline edge, and a shadow soft
    /// enough to read as paper, not elevation. The shadow is ink-tinted and
    /// effectively disappears in dark mode — there the hairline carries the edge.
    func warmCard(radius: CGFloat = Radius.card, fill: Color = .card) -> some View {
        self.background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.hairline, lineWidth: 0.5)
                )
                .shadow(color: Color(hex: 0x1D1D1F, opacity: 0.04), radius: 12, y: 4)
        )
    }
}

/// Section headers: dark, rounded, sentence-case — real anchors to scan by rather
/// than the default faint grey caps. (Grew up in MirrorView; shared per 0053.)
@ViewBuilder
func sectionHeader(_ title: String) -> some View {
    Text(title)
        .font(.system(.headline, design: .rounded).weight(.semibold))
        // An explicit Color, not the hierarchical `.primary`: inside a List header
        // the hierarchy resolves against the header's own secondary style.
        .foregroundStyle(Color.ink)
        .textCase(nil)
        .padding(.bottom, 2)
}
