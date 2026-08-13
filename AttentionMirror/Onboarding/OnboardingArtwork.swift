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
    /// Internal, not private, so `OnboardingFlowTests` can measure them against
    /// the design box. That test is why the truncation bug cannot come back.
    static let quotes: [(text: String, alignment: Alignment)] = [
        ("\u{201C}wondering if Sam posted\u{201D}", .leading),
        ("\u{201C}videos while I wait, I guess\u{201D}", .trailing),
        ("\u{201C}gotta check on my work nemesis\u{201D}", .center),
    ]

    /// Padding either side of a quote, inside its capsule.
    static let bubbleInset: CGFloat = 18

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
    private static let gap: CGFloat = 22

    var body: some View {
        ZStack(alignment: .bottom) {
            // Behind the quotes, deliberately. The arcs reach up past the disc
            // and into the lowest bubble; drawn in front they struck through
            // its words.
            arcs
            VStack(spacing: Self.gap) {
                ForEach(Array(Self.quotes.enumerated()), id: \.offset) { _, quote in
                    bubble(quote.text, alignment: quote.alignment)
                }
                micDisc
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Spoken reasons rising from a microphone: wondering if Sam posted, "
                            + "videos while I wait I guess, gotta check on my work nemesis")
    }

    private func bubble(_ text: String, alignment: Alignment) -> some View {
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
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    /// Two arcs, not a ripple: the stills come first, and a frozen ripple reads
    /// as a rendering bug rather than as sound. Each is centred on the disc,
    /// which sits half its height above the stack's bottom edge.
    private var arcs: some View {
        ForEach(1...2, id: \.self) { ring in
            let d = Self.disc + CGFloat(ring) * 34
            Circle()
                .trim(from: 0.58, to: 0.92)
                .stroke(OnboardingArt.arc, lineWidth: 2)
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
    /// Hand-placed, in unit coordinates. Deliberately not generated at render
    /// time: a random scatter would differ per launch and per golden.
    ///
    /// The shape is the mockup's — a **mound**, its top edge rising toward the
    /// centre so the lens sits on the crest of it. The first version spread
    /// dots evenly across the full width and read as a flat band with a circle
    /// floating over it. The field also stops at 0.11 and 0.89: in the mockup
    /// the pill is what reaches the full width, not the dots.
    private static let field: [CGPoint] = [
        CGPoint(x: 0.113, y: 0.924), CGPoint(x: 0.131, y: 0.922), CGPoint(x: 0.159, y: 0.850),
        CGPoint(x: 0.197, y: 0.836), CGPoint(x: 0.235, y: 0.783), CGPoint(x: 0.239, y: 0.770),
        CGPoint(x: 0.276, y: 0.678), CGPoint(x: 0.288, y: 0.719), CGPoint(x: 0.323, y: 0.727),
        CGPoint(x: 0.337, y: 0.701), CGPoint(x: 0.362, y: 0.565), CGPoint(x: 0.397, y: 0.577),
        CGPoint(x: 0.423, y: 0.546), CGPoint(x: 0.465, y: 0.687), CGPoint(x: 0.486, y: 0.535),
        CGPoint(x: 0.529, y: 0.487), CGPoint(x: 0.543, y: 0.703), CGPoint(x: 0.578, y: 0.521),
        CGPoint(x: 0.584, y: 0.490), CGPoint(x: 0.617, y: 0.592), CGPoint(x: 0.635, y: 0.722),
        CGPoint(x: 0.673, y: 0.545), CGPoint(x: 0.708, y: 0.572), CGPoint(x: 0.742, y: 0.700),
        CGPoint(x: 0.746, y: 0.813), CGPoint(x: 0.782, y: 0.812), CGPoint(x: 0.794, y: 0.863),
        CGPoint(x: 0.853, y: 0.841), CGPoint(x: 0.856, y: 0.860), CGPoint(x: 0.885, y: 0.931),
    ]

    /// The cluster the lens catches, in the same unit space — sitting on the
    /// crest of the mound, inside the circle.
    private static let caught: [CGPoint] = [
        CGPoint(x: 0.470, y: 0.150), CGPoint(x: 0.412, y: 0.255), CGPoint(x: 0.516, y: 0.238),
        CGPoint(x: 0.444, y: 0.345), CGPoint(x: 0.542, y: 0.330), CGPoint(x: 0.575, y: 0.418),
        CGPoint(x: 0.386, y: 0.392),
    ]

    /// The sentence the lens found. Internal so the tests can check it fits
    /// its pill — the same guard the quote bubbles have.
    static let insight = "you check the chat 10\u{00D7} more since muting it"
    /// Padding either side of the sentence, inside the pill.
    static let pillInset: CGFloat = 18

    /// The scatter occupies the top of the box and the pill the bottom, with
    /// the mockup's 22 between them: 132 + 22 + 44 makes 198.
    private static let fieldHeight: CGFloat = 132
    private static let lens: CGFloat = 86

    var body: some View {
        VStack(spacing: 22) {
            ZStack(alignment: .topLeading) {
                GeometryReader { geo in
                    let w = geo.size.width, h = geo.size.height
                    ZStack(alignment: .topLeading) {
                        // An open circle, so the dots it holds stay visible
                        // through it.
                        Circle()
                            .trim(from: 0.04, to: 0.96)
                            .stroke(OnboardingArt.gold, lineWidth: 2.5)
                            .frame(width: Self.lens, height: Self.lens)
                            .position(x: w * 0.47, y: h * 0.30)

                        ForEach(Array(Self.field.enumerated()), id: \.offset) { _, p in
                            dot(Tokens.chartPrimary).position(x: p.x * w, y: p.y * h)
                        }
                        ForEach(Array(Self.caught.enumerated()), id: \.offset) { _, p in
                            dot(OnboardingArt.gold).position(x: p.x * w, y: p.y * h)
                        }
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
                .frame(height: 44)
                .background(Capsule().fill(OnboardingArt.insightFill))
                .overlay(Capsule().strokeBorder(OnboardingArt.gold, lineWidth: 1.5))
        }
        .accessibilityElement()
        .accessibilityLabel("A lens over a scatter of reaches, finding: you check the chat "
                            + "ten times more since muting it")
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 9, height: 9)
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
