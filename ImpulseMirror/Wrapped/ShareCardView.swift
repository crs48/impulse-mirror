import SwiftUI

/// The export layout (0045): the same card face, at the fixed 9:16 story
/// geometry the share artifact uses (360x640 points, rendered @3x to
/// 1080x1920). Square corners: the PNG is the card, edge to edge.
struct ShareCardView: View {
    let card: ResolvedCard

    var body: some View {
        WrappedCardFace(card: card, corner: 0)
            .frame(width: 360, height: 640)
    }
}

/// The share-image machinery, generalized (0083 WP7): any SwiftUI view to a
/// shareable bitmap. ImageRenderer runs with an EMPTY environment (no color
/// scheme, no dynamic type), so everything the artwork depends on is
/// injected explicitly here — without this, gradients and text styles
/// resolve wrong off-screen. Callers pin their appearance on purpose: a
/// share artifact should render identically whatever the sender's settings
/// are. `ShareCardRenderer` below keeps its exact card-deck contract by
/// delegating here; the study report's block share is the other caller.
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

/// Renders one wrapped card to a shareable image — the card deck's renderer,
/// unchanged in contract (alive until Wave 3's swap PR), now a thin wrapper
/// over `ShareImageRenderer`.
enum ShareCardRenderer {
    @MainActor
    static func render(_ card: ResolvedCard) -> Image? {
        renderCG(card).map { Image(decorative: $0, scale: 3) }
    }

    /// The raw bitmap, separately so tests can verify the export geometry
    /// and that the injected dark environment actually reached the artwork.
    @MainActor
    static func renderCG(_ card: ResolvedCard) -> CGImage? {
        ShareImageRenderer.renderCG(ShareCardView(card: card),
                                    width: 360, height: 640,   // 1080x1920 @3x
                                    colorScheme: .dark)
    }
}

/// The share control for the card currently on screen. Glass wraps controls,
/// never data (0005) — this floats below the card, outside its bounds, so
/// both the export and a raw screenshot stay clean. Renders on demand, one
/// card at a time (a whole-deck eager render is an out-of-memory pattern).
struct WrappedShareBar: View {
    let card: ResolvedCard?

    @State private var exportImage: Image?
    @State private var confirmingOwnWords = false
    /// The ownWords card puts the user's transcribed speech on a shareable
    /// image — a new exposure surface (0045), so the first share asks once.
    @AppStorage("wrapped.ownWordsShareConfirmed") private var ownWordsConfirmed = false

    var body: some View {
        GlassControl {
            if needsConsent {
                Button {
                    confirmingOwnWords = true
                } label: {
                    shareLabel
                }
                .buttonStyle(.plain)
            } else if let exportImage, let card {
                ShareLink(
                    item: exportImage,
                    preview: SharePreview("My week, mirrored — \(card.copy.title)",
                                          image: exportImage)
                ) {
                    shareLabel
                }
                .buttonStyle(.plain)
                // 0052 — the 0007 viral loop's one measurable step. A count only:
                // never which card, which app, or what the card said.
                .simultaneousGesture(TapGesture().onEnded {
                    UsageAnalytics.shared.send(.weeklyReviewCardShared)
                })
            } else {
                shareLabel.opacity(0.4)
            }
        }
        .task(id: card?.id) {
            exportImage = nil
            guard let card else { return }
            exportImage = ShareCardRenderer.render(card)
        }
        .alert("Share your own words?", isPresented: $confirmingOwnWords) {
            Button("Share it") { ownWordsConfirmed = true }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("This card quotes something you said out loud this week. Once it leaves the app, it is out of the mirror.")
        }
        .accessibilityLabel("Share this card")
    }

    private var needsConsent: Bool {
        card?.kind == .ownWords && !ownWordsConfirmed
    }

    private var shareLabel: some View {
        Label("Share this card", systemImage: "square.and.arrow.up")
            .font(.system(.callout, design: .rounded).weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
    }
}
