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
    private static let quotes: [(text: String, alignment: Alignment)] = [
        ("\u{201C}wondering if Sam posted\u{201D}", .leading),
        ("\u{201C}videos while I wait, I guess\u{201D}", .trailing),
        ("\u{201C}gotta check on my work nemesis\u{201D}", .leading),
    ]

    /// Mockup measures: a bubble is 41 tall, the disc 90 across, and the three
    /// gaps between them 22 — which is what makes the box 279 tall.
    private static let bubbleHeight: CGFloat = 41
    private static let disc: CGFloat = 90
    private static let gap: CGFloat = 22

    var body: some View {
        VStack(spacing: Self.gap) {
            ForEach(Array(Self.quotes.enumerated()), id: \.offset) { _, quote in
                Text(quote.text)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .frame(height: Self.bubbleHeight)
                    .background(
                        Capsule().fill(Tokens.surfaceRaised)
                            .shadow(color: Tokens.cardShadow,
                                    radius: Tokens.cardShadowRadius / 2, y: 2)
                    )
                    .frame(maxWidth: .infinity, alignment: quote.alignment)
            }
            micDisc
        }
        .accessibilityElement()
        .accessibilityLabel("Spoken reasons rising from a microphone: wondering if Sam posted, "
                            + "videos while I wait I guess, gotta check on my work nemesis")
    }

    /// The disc, with the arcs the voice left behind it. Two arcs, not a
    /// ripple: the stills come first, and a frozen ripple reads as a rendering
    /// bug rather than as sound.
    private var micDisc: some View {
        ZStack {
            ForEach(1...2, id: \.self) { ring in
                Circle()
                    .trim(from: 0.58, to: 0.92)
                    .stroke(Tokens.chip, lineWidth: 2)
                    .frame(width: Self.disc + CGFloat(ring) * 34,
                           height: Self.disc + CGFloat(ring) * 34)
            }
            Circle()
                .fill(Tokens.chip)
                .frame(width: Self.disc, height: Self.disc)
                .overlay(
                    Image(systemName: "mic")
                        .font(.system(size: Self.disc * 0.34, weight: .regular))
                        .foregroundStyle(Tokens.onChip)
                )
        }
        // The arcs overhang the disc; the frame keeps the stack's height equal
        // to the disc so they do not add to the design box.
        .frame(width: Self.disc, height: Self.disc)
    }
}

// MARK: - Page 3 — find your patterns

/// A scatter of reaches with a lens over the cluster that turned out to mean
/// something, and the sentence it found. Design box 327 × 198.
struct PatternsArt: View {
    /// Hand-placed, in unit coordinates. Deliberately not generated: a random
    /// scatter would differ per launch and per golden, and this one is
    /// composed — the caught cluster is denser than the field around it.
    private static let field: [CGPoint] = [
        CGPoint(x: 0.03, y: 0.72), CGPoint(x: 0.08, y: 0.60), CGPoint(x: 0.10, y: 0.80),
        CGPoint(x: 0.16, y: 0.66), CGPoint(x: 0.19, y: 0.86), CGPoint(x: 0.23, y: 0.55),
        CGPoint(x: 0.26, y: 0.74), CGPoint(x: 0.31, y: 0.62), CGPoint(x: 0.34, y: 0.83),
        CGPoint(x: 0.38, y: 0.70), CGPoint(x: 0.42, y: 0.57), CGPoint(x: 0.45, y: 0.79),
        CGPoint(x: 0.49, y: 0.68), CGPoint(x: 0.53, y: 0.86), CGPoint(x: 0.57, y: 0.60),
        CGPoint(x: 0.61, y: 0.76), CGPoint(x: 0.66, y: 0.64), CGPoint(x: 0.70, y: 0.82),
        CGPoint(x: 0.74, y: 0.54), CGPoint(x: 0.78, y: 0.71), CGPoint(x: 0.83, y: 0.62),
        CGPoint(x: 0.87, y: 0.80), CGPoint(x: 0.92, y: 0.68), CGPoint(x: 0.96, y: 0.77),
        CGPoint(x: 0.30, y: 0.90), CGPoint(x: 0.63, y: 0.92), CGPoint(x: 0.47, y: 0.94),
    ]

    /// The cluster the lens catches, in the same unit space.
    private static let caught: [CGPoint] = [
        CGPoint(x: 0.44, y: 0.18), CGPoint(x: 0.38, y: 0.30), CGPoint(x: 0.48, y: 0.28),
        CGPoint(x: 0.41, y: 0.40), CGPoint(x: 0.51, y: 0.36), CGPoint(x: 0.55, y: 0.46),
        CGPoint(x: 0.33, y: 0.34),
    ]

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

            Text("you check the chat 10\u{00D7} more since muting it")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 18)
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
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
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
