import SwiftUI

/// A control surface that uses Liquid Glass on iOS 26+ and a legible system
/// material below (0005). Data never renders directly on glass — this wraps
/// *controls* only.
///
/// 0021 adds two knobs: `tint` (a faint colored glass for a prominent control like
/// the pinned "Open" button) and `interactive` (off for a text field, which
/// shouldn't bounce on touch). Existing callers are unaffected by the defaults.
struct GlassControl<Content: View>: View {
    var shape: AnyShape
    var interactive: Bool
    var tint: Color?
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(shape: some Shape = Capsule(),
         interactive: Bool = true,
         tint: Color? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.shape = AnyShape(shape)
        self.interactive = interactive
        self.tint = tint
        self.content = content
    }

    var body: some View {
        if #available(iOS 26, macOS 26, *), !reduceTransparency {
            content().glassEffect(glassValue, in: shape)
        } else {
            content().background(fallbackStyle, in: shape)
        }
    }

    @available(iOS 26, macOS 26, *)
    private var glassValue: Glass {
        var g: Glass = .regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }

    private var fallbackStyle: AnyShapeStyle {
        if let tint { return AnyShapeStyle(tint.opacity(0.18)) }
        return AnyShapeStyle(.regularMaterial)
    }
}

/// Groups several glass elements so they sample the same background and blend as one
/// cohesive system (0021) — instead of rendering as independent, overlapping blurs.
/// A no-op passthrough below iOS 26.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: () -> Content

    init(spacing: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

extension View {
    /// A bottom region that **reserves space** (so scroll content rests above it by
    /// default) while letting that content scroll **translucently underneath** it.
    /// The recommendation chips and input field float directly *in* the chat feed —
    /// there is intentionally **no bar/panel background** (0023 revision). The glass
    /// comes from the controls themselves (`GlassControl`), and `softBottomScrollEdge()`
    /// keeps content legible as it passes under on iOS 26. Uses `safeAreaInset` on
    /// every version; `safeAreaBar`'s painted bar is avoided so the chips read as part
    /// of the conversation rather than a separate panel.
    func floatingBottomBar<C: View>(@ViewBuilder _ content: @escaping () -> C) -> some View {
        self.safeAreaInset(edge: .bottom, content: content)
    }

    /// Soft scroll-edge effect at the bottom so messages fade legibly as they pass
    /// under the floating glass bar (0021). No-op below iOS 26.
    @ViewBuilder
    func softBottomScrollEdge() -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
    }
}
