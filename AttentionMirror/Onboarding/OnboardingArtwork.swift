import SwiftUI

/// The four carousel illustrations (0072), drawn rather than shipped as
/// images: they are built from tokens, a handful of SF Symbols, and shapes, so
/// they follow the appearance and Dynamic Type instead of freezing one
/// rendering into a PNG.
///
/// Geometry is expressed as fractions of a `size` the page passes in, so each
/// drawing scales as one object between an iPhone SE and a Pro Max rather than
/// having its parts drift apart. The numbers come from measuring the mockups
/// at 402pt wide.

// MARK: - The home-screen grid

/// The 3×3 of pretend apps. Pages 1 and 4 both draw it, which is the point:
/// the closing page is a callback to the opening one, at a different size and
/// inside the mirror.
struct AppTileGrid: View {
    /// Edge length of one tile.
    var tile: CGFloat = 56
    /// Gap between tiles.
    var gap: CGFloat = 22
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
                    // Pinned to the tile, not to text: these are drawings of
                    // app icons, and a glyph that grew with Dynamic Type would
                    // burst its tile.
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

/// The grid, with the mark landing on the middle tile.
struct MirrorOnAppArt: View {
    var body: some View {
        AppTileGrid(highlightsMirroredTile: true)
            .overlay(alignment: .center) {
                // The disc sits low-right of the highlighted tile, the way a
                // badge would, rather than centred on it: centred it reads as
                // the tile's own icon instead of something placed over it.
                Circle()
                    .fill(Tokens.chip)
                    .frame(width: 56, height: 56)
                    .overlay(MirrorMark(height: 24).foregroundStyle(Tokens.onChip))
                    .offset(x: 36, y: 34)
            }
            .accessibilityElement()
            .accessibilityLabel("A grid of apps, with an Attention Mirror placed over one of them")
    }
}

// MARK: - Page 2 — reflect for a moment

/// Three overheard reasons, staggered, above the mic disc they were spoken
/// into. The words are the product's actual voice: unedited, unflattering,
/// and in the first person.
struct ReflectArt: View {
    /// Fixed rather than random: the drawing must be identical on every
    /// launch and in every golden.
    private static let quotes: [(text: String, alignment: Alignment)] = [
        ("\u{201C}wondering if Sam posted\u{201D}", .leading),
        ("\u{201C}videos while I wait, I guess\u{201D}", .trailing),
        ("\u{201C}gotta check on my work nemesis\u{201D}", .leading),
    ]

    var body: some View {
        VStack(spacing: 14) {
            ForEach(Array(Self.quotes.enumerated()), id: \.offset) { _, quote in
                Text(quote.text)
                    .font(.amBody)
                    .foregroundStyle(Tokens.textPrimary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(
                        Capsule().fill(Tokens.surfaceRaised)
                            .shadow(color: Tokens.cardShadow,
                                    radius: Tokens.cardShadowRadius / 2, y: 2)
                    )
                    .frame(maxWidth: .infinity, alignment: quote.alignment)
            }
            micDisc
                .padding(.top, 4)
        }
        .accessibilityElement()
        .accessibilityLabel("Spoken reasons rising from a microphone: wondering if Sam posted, "
                            + "videos while I wait I guess, gotta check on my work nemesis")
    }

    /// The disc, with the arcs the voice leaves behind it. Two arcs, not a
    /// full ripple animation: the stills come first, and a static ripple that
    /// never moves reads as a rendering bug.
    private var micDisc: some View {
        ZStack {
            ForEach(1...2, id: \.self) { ring in
                Circle()
                    .trim(from: 0.56, to: 0.94)
                    .stroke(Tokens.chip, lineWidth: 2)
                    .frame(width: 100 + CGFloat(ring) * 46,
                           height: 100 + CGFloat(ring) * 46)
            }
            Circle()
                .fill(Tokens.chip)
                .frame(width: 100, height: 100)
                .overlay(
                    Image(systemName: "mic")
                        .font(.system(size: 34, weight: .regular))
                        .foregroundStyle(Tokens.onChip)
                )
        }
    }
}

// MARK: - Page 3 — find your patterns

/// A scatter of reaches with a lens over the cluster that turned out to mean
/// something, and the sentence it found.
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

    var body: some View {
        VStack(spacing: 22) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack(alignment: .topLeading) {
                    // The lens: an open circle, so the dots it holds stay
                    // visible through it.
                    Circle()
                        .trim(from: 0.04, to: 0.96)
                        .stroke(OnboardingArt.gold, lineWidth: 2.5)
                        .frame(width: w * 0.42, height: w * 0.42)
                        .position(x: w * 0.475, y: h * 0.33)

                    ForEach(Array(Self.field.enumerated()), id: \.offset) { _, p in
                        Circle()
                            .fill(Tokens.chartPrimary)
                            .frame(width: 9, height: 9)
                            .position(x: p.x * w, y: p.y * h)
                    }
                    ForEach(Array(Self.caught.enumerated()), id: \.offset) { _, p in
                        Circle()
                            .fill(OnboardingArt.gold)
                            .frame(width: 9, height: 9)
                            .position(x: p.x * w, y: p.y * h)
                    }
                }
            }
            .frame(height: 150)

            Text("you check the chat 10\u{00D7} more since muting it")
                .font(.amBody.weight(.semibold))
                .foregroundStyle(Tokens.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Capsule().fill(OnboardingArt.insightFill))
                .overlay(Capsule().strokeBorder(OnboardingArt.gold, lineWidth: 1.5))
        }
        .accessibilityElement()
        .accessibilityLabel("A lens over a scatter of reaches, finding: you check the chat "
                            + "ten times more since muting it")
    }
}

// MARK: - Page 4 — your apps, on your terms

/// The grid again, smaller, held inside the mirror — and one habit drifting
/// off the top of it.
struct OnYourTermsArt: View {
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .fill(OnboardingArt.mirrorDisc)
                .frame(width: 232, height: 232)
                .overlay(AppTileGrid(tile: 46, gap: 16))

            Text("doomscroll")
                .font(.amCaption.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(OnboardingArt.ghostFill))
                // Tilted and pushed off the disc: it is leaving, not labelling.
                .rotationEffect(.degrees(-4))
                .offset(x: 34, y: -14)
        }
        .accessibilityElement()
        .accessibilityLabel("Your apps held inside the mirror, with a doomscrolling habit "
                            + "drifting away")
    }
}
