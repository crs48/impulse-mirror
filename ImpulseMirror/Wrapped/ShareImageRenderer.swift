import SwiftUI

/// The share-image machinery, generalized (0083 WP7): any SwiftUI view to a
/// shareable bitmap. ImageRenderer runs with an EMPTY environment (no color
/// scheme, no dynamic type), so everything the artwork depends on is
/// injected explicitly here — without this, gradients and text styles
/// resolve wrong off-screen. Callers pin their appearance on purpose: a
/// share artifact should render identically whatever the sender's settings
/// are.
///
/// This began life as `ShareCardView.swift`, the wrapped card's 1080x1920
/// export. The card deck is retired (0080 swap) and its renderer, share bar,
/// and consent alert went with it; the study report's block share
/// (`ReportShare`) is the surviving caller.
enum ShareImageRenderer {
    @MainActor
    static func render<Content: View>(
        _ content: Content, width: CGFloat, height: CGFloat? = nil,
        scale: CGFloat = 3, colorScheme: ColorScheme,
        dynamicTypeSize: DynamicTypeSize = .large
    ) -> Image? {
        renderCG(content, width: width, height: height, scale: scale,
                 colorScheme: colorScheme, dynamicTypeSize: dynamicTypeSize)
            .map { Image(decorative: $0, scale: scale) }
    }

    /// The raw bitmap, separately so tests can verify export geometry and
    /// that the injected environment actually reached the artwork.
    @MainActor
    static func renderCG<Content: View>(
        _ content: Content, width: CGFloat, height: CGFloat? = nil,
        scale: CGFloat = 3, colorScheme: ColorScheme,
        dynamicTypeSize: DynamicTypeSize = .large
    ) -> CGImage? {
        let renderer = ImageRenderer(
            content: content
                .environment(\.colorScheme, colorScheme)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
        )
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        return renderer.cgImage
    }
}
