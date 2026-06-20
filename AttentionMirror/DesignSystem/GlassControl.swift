import SwiftUI

/// A control surface that uses Liquid Glass on iOS 26+ and a legible system
/// material below (0005). Data never renders directly on glass — this wraps
/// *controls* only.
struct GlassControl<Content: View>: View {
    var shape: AnyShape
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(shape: some Shape = Capsule(), @ViewBuilder content: @escaping () -> Content) {
        self.shape = AnyShape(shape)
        self.content = content
    }

    var body: some View {
        if #available(iOS 26, *), !reduceTransparency {
            content().glassEffect(.regular.interactive(), in: shape)
        } else {
            content().background(.regularMaterial, in: shape)
        }
    }
}
