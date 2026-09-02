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
