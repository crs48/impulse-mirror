import SwiftUI

/// The four carousel illustrations (0072), drawn rather than shipped as
/// images: they are built from tokens, a handful of SF Symbols, and shapes, so
/// they follow the appearance instead of freezing one rendering into a PNG.
///
/// **Each drawing lays itself out at a fixed design size**, the one measured
/// off its mockup, and `ScaledArt` scales the finished thing to whatever space
/// the page has. That split is deliberate. Laying these out against the live
/// screen size let their parts move independently — tiles keeping their 56pt
/// while the gaps shrank, a mic disc holding still while the bubbles reflowed
/// around it — and the compositions came apart on a small phone. A uniform
/// scale cannot do that.
///
/// So: the numbers below are in mockup points and should be read as ratios.
/// Changing one changes the drawing's proportions; changing the design size in
/// `OnboardingPage.artDesignSize` without changing these crops it.

// MARK: - The home-screen grid

/// The 3×3 of pretend apps. Pages 1 and 4 both draw it, which is the point:
/// the closing page is a callback to the opening one, at a different size and
/// inside the mirror.
struct AppTileGrid: View {
    /// Edge length of one tile. 55.5 and 22.5 are the mockup's own measures;
    /// three tiles and two gaps make the 211.5 the design box is built on.
    var tile: CGFloat = 55.5
    var gap: CGFloat = 22.5
    /// Draw the mirrored tile with the dark outline (page 1 only).
    var highlightsMirroredTile = false

    private var corner: CGFloat { tile * 0.28 }

    var body: some View {
        VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { column in
                        tileView(OnboardingArt.tiles[row * 3 + column])
                    }
                }
            }
        }
    }

    private func tileView(_ t: OnboardingArt.Tile) -> some View {
        let isMirrored = highlightsMirroredTile && t.id == OnboardingArt.mirroredTileIndex
        return RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(t.fill)
            .frame(width: tile, height: tile)
            .overlay(
                Image(systemName: t.symbol)
                    // Sized to the tile, never to text: these are drawings of
                    // app icons, and a glyph that grew with Dynamic Type would
                    // burst the tile holding it.
                    .font(.system(size: tile * 0.36, weight: .regular))
                    // Always dark ink, never `textPrimary`: the tiles keep
                    // their pastels at night, so bone would vanish on them.
                    // Same reasoning as `Tokens.onChip` on the sand chip.
                    .foregroundStyle(Tokens.onChip)
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Tokens.textPrimary, lineWidth: isMirrored ? 2 : 0)
            )
            .scaleEffect(isMirrored ? 1.06 : 1)
    }
}

// MARK: - Page 1 — put a mirror in front of any app

/// The grid, with the mark landing on the middle tile. Design box 213 × 214.
struct MirrorOnAppArt: View {
    var body: some View {
        AppTileGrid(highlightsMirroredTile: true)
            .overlay(alignment: .center) {
                // Low and right of the highlighted tile, the way a badge sits.
                // Centred on it, the mark reads as that tile's own icon rather
                // than as something placed over it.
                Circle()
                    .fill(Tokens.chip)
                    .frame(width: 58, height: 58)
                    .overlay(MirrorMark(height: 25).foregroundStyle(Tokens.onChip))
                    .offset(x: 36, y: 33)
            }
            .accessibilityElement()
            .accessibilityLabel("A grid of apps, with an Attention Mirror placed over one of them")
    }
}

// MARK: - Page 2 — reflect for a moment

/// Three overheard reasons, staggered, above the mic disc they were spoken
/// into. The words are the product's actual voice: unedited, unflattering, and
/// in the first person. Design box 281 × 279.
struct ReflectArt: View {
    /// Fixed rather than generated: the drawing must be identical on every
    /// launch and in every golden.
    ///
    /// The alignments are the mockup's stagger — left, right, and the longest
    /// one centred beneath them.
    /// The three overheard reasons, furthest from the mic first.
    ///
    /// `offset` swings each one off centre and `tilt` angles it toward the
    /// disc. Both shrink as the quote gets nearer, so the three read as
    /// **travelling in** rather than as a list: a wide swing up top, almost
    /// square on by the time a quote reaches the arcs. The first pass put them
    /// at the left edge, the right edge and the centre with no tilt and equal
    /// gaps, which is a zig-zag list — three things stacked, related to
    /// nothing.
    ///
    /// Internal, not private, so `OnboardingFlowTests` can measure them
    /// against the design box. That test is why the truncation cannot return.
    static let quotes: [(text: String, offset: CGFloat, tilt: Double)] = [
        ("\u{201C}wondering if Sam posted\u{201D}",       -40,  3.5),
        ("\u{201C}videos while I wait, I guess\u{201D}",   32, -3.0),
        ("\u{201C}gotta check on my work nemesis\u{201D}", -6,  1.0),
    ]

    /// Padding either side of a quote, inside its capsule.
    static let bubbleInset: CGFloat = 18

    /// Gaps between the quotes, closing up as they near the disc — the visual
    /// equivalent of arriving.
    static let quoteGaps: [CGFloat] = [24, 18, 12]

    /// Mockup measures: a bubble is 41 tall, the disc 90 across, and the three
    /// gaps between them 22 — which is what makes the box 279 tall.
    ///
    /// The **width** is not the mockup's. Its longest quote is 252pt; the same
    /// string in SF Rounded, which is what this app actually sets, is 293. The
    /// box was 281 and the quote truncated to "work neme…" on device. The 325
    /// keeps the mockup's proportion of longest-bubble to box (about 0.9) at
    /// the app's own typeface — see `OnboardingPage.artDesignSize`, which has
    /// to agree with it.
    private static let bubbleHeight: CGFloat = 41
    private static let disc: CGFloat = 90

    var body: some View {
        ZStack(alignment: .bottom) {
            // Behind the quotes, deliberately. The arcs reach up past the disc
            // and into the lowest bubble; drawn in front they struck through
            // its words.
            arcs
            VStack(spacing: 0) {
                ForEach(Array(Self.quotes.enumerated()), id: \.offset) { index, quote in
                    bubble(quote.text, offset: quote.offset, tilt: quote.tilt)
                    Spacer(minLength: 0)
                        .frame(height: Self.quoteGaps[index])
                }
                micDisc
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Spoken reasons travelling toward a microphone: wondering if Sam "
                            + "posted, videos while I wait I guess, gotta check on my work nemesis")
    }

    private func bubble(_ text: String, offset: CGFloat, tilt: Double) -> some View {
        Text(text)
            .font(OnboardingArt.quoteFont)
            .foregroundStyle(Tokens.textPrimary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Self.bubbleInset)
            .frame(height: Self.bubbleHeight)
            .background(
                Capsule().fill(Tokens.surfaceRaised)
                    .shadow(color: Tokens.cardShadow,
                            radius: Tokens.cardShadowRadius / 2, y: 2)
            )
            .rotationEffect(.degrees(tilt))
            .offset(x: offset)
    }

    /// Three arcs opening upward, widening as they rise, so the disc reads as
    /// listening to what is coming down rather than as a button under a list.
    /// Each is centred on the disc, which sits half its height above the
    /// stack's bottom edge; the outer ones fade, which is what keeps a static
    /// drawing from looking like three fixed rings.
    ///
    /// Arcs, not a ripple: the stills come first, and a frozen ripple reads as
    /// a rendering bug rather than as sound.
    private var arcs: some View {
        ForEach(1...3, id: \.self) { ring in
            let d = Self.disc + CGFloat(ring) * 42
            Circle()
                .trim(from: 0.56, to: 0.94)
                .stroke(OnboardingArt.arc, lineWidth: 2)
                .opacity(1.0 - Double(ring - 1) * 0.28)
                .frame(width: d, height: d)
                .offset(y: d / 2 - Self.disc / 2)
        }
    }

    private var micDisc: some View {
        Circle()
            .fill(Tokens.chip)
            .frame(width: Self.disc, height: Self.disc)
            .overlay(
                Image(systemName: "mic")
                    .font(.system(size: Self.disc * 0.34, weight: .regular))
                    .foregroundStyle(Tokens.onChip)
            )
    }
}

// MARK: - Page 3 — find your patterns

/// A scatter of reaches with a lens over the cluster that turned out to mean
/// something, and the sentence it found. Design box 327 × 198.
struct PatternsArt: View {
    // Every number below was **extracted from the mockup PNG**, not authored:
    // a connected-component pass over `03-onboarding-patterns.png` for the two
    // ink colours, then a least-squares circle fit for the lens. Two rounds of
    // hand-placing this scatter produced something that read as a flat band
    // with a circle floating over it, because the arrangement is not the kind
    // of thing you can eyeball — it is a lattice, and which dots the lens
    // catches is the whole point of the drawing.
    //
    // Re-extract with the script recorded in docs/explorations/0072 if the
    // mockup is ever redrawn. Positions are unit fractions of the 327 × 126
    // field box, which is why they survive scaling.

    /// The field of ordinary reaches.
    private static let field: [CGPoint] = [
        CGPoint(x: 0.125, y: 0.967), CGPoint(x: 0.149, y: 0.832), CGPoint(x: 0.192, y: 0.935),
        CGPoint(x: 0.259, y: 0.634), CGPoint(x: 0.259, y: 0.904), CGPoint(x: 0.284, y: 0.769),
        CGPoint(x: 0.326, y: 0.967), CGPoint(x: 0.351, y: 0.832), CGPoint(x: 0.394, y: 0.665),
        CGPoint(x: 0.394, y: 0.935), CGPoint(x: 0.418, y: 0.800), CGPoint(x: 0.460, y: 0.651),
        CGPoint(x: 0.461, y: 0.904), CGPoint(x: 0.462, y: 0.613), CGPoint(x: 0.485, y: 0.769),
        CGPoint(x: 0.528, y: 0.697), CGPoint(x: 0.528, y: 0.967), CGPoint(x: 0.553, y: 0.832),
        CGPoint(x: 0.596, y: 0.935), CGPoint(x: 0.620, y: 0.800), CGPoint(x: 0.663, y: 0.904),
        CGPoint(x: 0.730, y: 0.967), CGPoint(x: 0.755, y: 0.832), CGPoint(x: 0.797, y: 0.665),
        CGPoint(x: 0.797, y: 0.935), CGPoint(x: 0.822, y: 0.800), CGPoint(x: 0.865, y: 0.904),
    ]

    /// The six the lens caught. Six, not the seven I first assumed — the
    /// extraction settled it.
    private static let caught: [CGPoint] = [
        CGPoint(x: 0.394, y: 0.396), CGPoint(x: 0.418, y: 0.531), CGPoint(x: 0.461, y: 0.364),
        CGPoint(x: 0.485, y: 0.229), CGPoint(x: 0.485, y: 0.499), CGPoint(x: 0.528, y: 0.427),
    ]

    /// Fitted, not eyeballed: centre in unit space, diameter in design points,
    /// and the arc actually drawn. The gap runs 234°–294° clockwise from 3
    /// o'clock, which puts the opening at the top and slightly left.
    private static let lensCentre = CGPoint(x: 0.473, y: 0.317)
    private static let lensDiameter: CGFloat = 80
    private static let lensDrawn: CGFloat = 300.0 / 360.0
    private static let lensStart: Double = 294

    /// The sentence the lens found. Internal so the tests can check it fits
    /// its pill — the same guard the quote bubbles have.
    static let insight = "you check the chat 10\u{00D7} more since muting it"
    /// Padding either side of the sentence, inside the pill.
    static let pillInset: CGFloat = 18

    /// The mockup's own division of the 198: field, gap, pill.
    private static let fieldHeight: CGFloat = 126
    private static let dot: CGFloat = 7.5

    var body: some View {
        VStack(spacing: 34) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack(alignment: .topLeading) {
                    // An open circle, so the dots it holds stay visible
                    // through it.
                    Circle()
                        .trim(from: 0, to: Self.lensDrawn)
                        .rotation(.degrees(Self.lensStart))
                        .stroke(OnboardingArt.gold, lineWidth: 2.5)
                        .frame(width: Self.lensDiameter, height: Self.lensDiameter)
                        .position(x: Self.lensCentre.x * w, y: Self.lensCentre.y * h)

                    ForEach(Array(Self.field.enumerated()), id: \.offset) { _, p in
                        mark(Tokens.chartPrimary).position(x: p.x * w, y: p.y * h)
                    }
                    ForEach(Array(Self.caught.enumerated()), id: \.offset) { _, p in
                        mark(OnboardingArt.gold).position(x: p.x * w, y: p.y * h)
                    }
                }
            }
            .frame(height: Self.fieldHeight)

            Text(Self.insight)
                .font(OnboardingArt.pillFont)
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Self.pillInset)
                .frame(height: 38)
                .background(Capsule().fill(OnboardingArt.insightFill))
                .overlay(Capsule().strokeBorder(OnboardingArt.gold, lineWidth: 1.5))
        }
        .accessibilityElement()
        .accessibilityLabel("A lens over a scatter of reaches, finding: you check the chat "
                            + "ten times more since muting it")
    }

    /// 7.5, measured — not the 9 the first pass guessed at.
    private func mark(_ color: Color) -> some View {
        Circle().fill(color).frame(width: Self.dot, height: Self.dot)
    }
}

// MARK: - Page 4 — your apps, on your terms

/// The grid again, smaller, held inside the mirror — and one habit drifting
/// off the top of it. Design box 239 × 296.
struct OnYourTermsArt: View {
    /// Mockup measures: the disc is 232 across and the ghost pill overhangs it
    /// to the top and right, which is where the extra 7 × 64 of the box goes.
    private static let disc: CGFloat = 232

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .fill(OnboardingArt.mirrorDisc)
                .frame(width: Self.disc, height: Self.disc)
                // 46 and 16 keep the grid's proportions while fitting inside
                // the disc: three tiles and two gaps make 170, comfortably
                // inside 232's inscribed square.
                .overlay(AppTileGrid(tile: 46, gap: 16))
                .padding(.top, 32)

            Text("doomscroll")
                .font(OnboardingArt.pillFont)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Capsule().fill(OnboardingArt.ghostFill))
                // Tilted and pushed clear of the disc: it is leaving, not
                // labelling.
                .rotationEffect(.degrees(-4))
        }
        .frame(width: 239, height: 296, alignment: .topTrailing)
        .accessibilityElement()
        .accessibilityLabel("Your apps held inside the mirror, with a doomscrolling habit "
                            + "drifting away")
    }
}
