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
///
/// The tiles are static and the mark is the only thing that moves: it bobs,
/// and a halo pulses out of it. That division is the drawing's argument — the
/// apps sit there being apps, and the mirror is the live thing you put in
/// front of them.
struct MirrorOnAppArt: View {
    var isAnimating = false

    private static let disc: CGFloat = 58

    var body: some View {
        AppTileGrid(highlightsMirroredTile: true)
            .overlay(alignment: .center) { mark }
            .accessibilityElement()
            .accessibilityLabel("A grid of apps, with an Attention Mirror placed over one of them")
    }

    private var mark: some View {
        AmbientTimeline(isAnimating: isAnimating) { t in
            let bob = OnboardingMotion.float(t, duration: 3.6)
            let pulse = OnboardingMotion.halo(t, duration: 3.0)
            ZStack {
                // The halo is a full-size disc under the mark, expanding out
                // of it and fading. Under, not over: over the sand it would
                // wash the glyph out at every pulse.
                Circle()
                    .fill(Tokens.chip)
                    .frame(width: Self.disc, height: Self.disc)
                    .scaleEffect(pulse.scale)
                    .opacity(pulse.opacity)
                Circle()
                    .fill(Tokens.chip)
                    .frame(width: Self.disc, height: Self.disc)
                    // The mark sits on the tiles rather than the ground, so it
                    // needs its own lift to read as placed *over* them
                    // (Ananta, 2026-08-14). Stronger than a card's, and dark
                    // only: at night the sand is already the brightest thing
                    // on the screen.
                    .shadow(color: OnboardingArt.discShadow, radius: 10, y: 3)
                    .overlay(MirrorMark(height: 25).foregroundStyle(Tokens.onChip))
            }
            // Low and right of the highlighted tile, the way a badge sits.
            // Centred on it, the mark reads as that tile's own icon rather
            // than as something placed over it.
            .offset(x: 36, y: 33 + bob)
        }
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
    /// `bob` and `lag` desync the three deliberately: near-but-unequal periods
    /// with staggered starts never come back into step, so they read as three
    /// separate thoughts rather than one object with three parts.
    static let quotes: [(text: String, offset: CGFloat, tilt: Double,
                         bob: Double, lag: Double)] = [
        ("\u{201C}wondering if Sam posted\u{201D}",       -40,  3.5, 3.4, 0.0),
        ("\u{201C}videos while I wait, I guess\u{201D}",   32, -3.0, 4.1, 0.9),
        ("\u{201C}gotta check on my work nemesis\u{201D}", -6,  1.0, 3.7, 1.8),
    ]

    /// Three sparks in the gaps between the quotes, breathing out of step.
    /// One is the mockup's, at (289, 381) in its coordinates; the other two
    /// are placed in the free space either side, since the spec asks for three.
    static let sparks: [(at: CGPoint, lag: Double)] = [
        (CGPoint(x: 272, y: 22), 0.4),
        (CGPoint(x: 46, y: 88), 1.2),
        (CGPoint(x: 256, y: 192), 2.0),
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

    var isAnimating = false

    var body: some View {
        AmbientTimeline(isAnimating: isAnimating) { t in
            ZStack(alignment: .bottom) {
                // Behind the quotes, deliberately. The arcs reach up past the
                // disc and into the lowest bubble; drawn in front they struck
                // through its words. Static, per the spec — the breathing is
                // the mic's halos, and moving both would be a busy screen.
                arcs
                sparkLayer(t)
                VStack(spacing: 0) {
                    ForEach(Array(Self.quotes.enumerated()), id: \.offset) { index, quote in
                        bubble(quote.text, offset: quote.offset, tilt: quote.tilt)
                            .offset(y: OnboardingMotion.float(t, duration: quote.bob,
                                                              delay: quote.lag))
                        Spacer(minLength: 0)
                            .frame(height: Self.quoteGaps[index])
                    }
                    micDisc(t)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Spoken reasons travelling toward a microphone: wondering if Sam "
                            + "posted, videos while I wait I guess, gotta check on my work nemesis")
    }

    /// The sparks sit in the box's own coordinates, so they stay put while the
    /// quotes above them bob.
    private func sparkLayer(_ t: Double?) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(Self.sparks.enumerated()), id: \.offset) { _, spark in
                let s = OnboardingMotion.twinkle(t, duration: 3.0, delay: spark.lag)
                Circle()
                    .fill(OnboardingArt.gold)
                    .frame(width: 4, height: 4)
                    .scaleEffect(s.scale)
                    .opacity(s.opacity)
                    .position(x: spark.at.x, y: spark.at.y)
            }
        }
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

    /// Two halo layers on the same 2.2s pulse, the second half a cycle behind,
    /// so one is always leaving as the other starts: the disc breathes
    /// continuously instead of pulsing and pausing.
    private func micDisc(_ t: Double?) -> some View {
        ZStack {
            ForEach([0.0, 1.1], id: \.self) { lag in
                let pulse = OnboardingMotion.halo(t, duration: 2.2, delay: lag)
                Circle()
                    .fill(Tokens.chip)
                    .frame(width: Self.disc, height: Self.disc)
                    .scaleEffect(pulse.scale)
                    .opacity(pulse.opacity)
            }
            Circle()
                .fill(Tokens.chip)
                .frame(width: Self.disc, height: Self.disc)
                .shadow(color: OnboardingArt.discShadow, radius: 10, y: 3)
                .overlay(
                    Image(systemName: "mic")
                        .font(.system(size: Self.disc * 0.34, weight: .regular))
                        .foregroundStyle(Tokens.onChip)
                )
        }
    }
}

// MARK: - Page 3 — find your patterns

/// A scatter of reaches with a lens over the cluster that turned out to mean
/// something, and the sentence it found. Design box 327 × 198.
struct PatternsArt: View {
    // The graph itself is **design's own SVG**, shipped as an asset
    // (`Assets.xcassets/PatternGraph.imageset`) rather than rebuilt in code.
    //
    // Two rounds of hand-placing this scatter, and then a third pass tracing
    // it out of the mockup PNG, all read wrong — the arrangement is a lattice,
    // and which dots the lens catches is the whole point of the drawing.
    // Neither survives being eyeballed, and even the trace got it wrong: it
    // reported 27 ink dots and 6 gold where the SVG has 26 and 7.
    //
    // The asset carries a **dark variant** rather than being a template,
    // because the drawing is two-coloured and a template is a single-colour
    // mask. The two files differ by one substitution — `#1d1d1f` (ink900) for
    // `#f4f1ea` (bone100), which is exactly the pair `Tokens.chartPrimary`
    // resolves to — and the gold is pinned across both, as everywhere else in
    // these illustrations. On a redraw, drop in the new SVG and regenerate the
    // dark one:
    //
    //     sed 's/#1d1d1f/#f4f1ea/g' pattern-graph.svg > pattern-graph-dark.svg

    /// The SVG's viewBox is `viewBox="14 62 276 144"`, in points — the drawing
    /// inside it is 250 × 126, matching the mockup's field almost exactly.
    /// Rendered 15% up from that (Ananta, 2026-08-14: "a little bigger"),
    /// which it can afford: this is the one page whose art is much shorter
    /// than the band it sits in.
    private static let graph = CGSize(width: 276 * 1.15, height: 144 * 1.15)

    /// The sentence the lens found. Internal so the tests can check it fits
    /// its pill — the same guard the quote bubbles have.
    static let insight = "you check the chat 10\u{00D7} more since muting it"
    /// Padding either side of the sentence, inside the pill.
    static let pillInset: CGFloat = 18

    var body: some View {
        VStack(spacing: 16) {
            Image(decorative: "PatternGraph")
                .resizable()
                .scaledToFit()
                .frame(width: Self.graph.width, height: Self.graph.height)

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
}

// MARK: - Page 4 — your apps, on your terms

/// The grid again, smaller, held inside the mirror — and the habits that come
/// at it breaking up on contact. Design box 268 × 272.
///
/// Three pills drift in from outside, and each bursts the instant it touches
/// the circle: the mirror as something that holds your apps and keeps the
/// rest off. They share one 6.6s cycle 2.2s apart, so there is exactly one
/// burst every 2.2 seconds and never two at once.
struct OnYourTermsArt: View {
    var isAnimating = false

    private static let disc: CGFloat = 232
    private static let box = CGSize(width: 268, height: 272)
    /// Centre of the disc within the box.
    private static let centre = CGPoint(x: 134, y: 122)

    /// Each habit: where it lands, how it sits, and where it comes in from.
    /// `start` points away from the circle, so the drift is always inward.
    private static let habits: [(text: String, at: CGPoint, tilt: Double,
                                 start: CGSize, delay: Double)] = [
        ("doomscroll",         CGPoint(x: 220.7, y: 50.6),  -4, CGSize(width: 12, height: -9),  0.0),
        ("dopamine addiction", CGPoint(x: 134.0, y: 247.0),  5, CGSize(width: 0,  height: 16),  2.2),
        ("brain rot",          CGPoint(x: 42.6,  y: 50.6),  -6, CGSize(width: -11, height: -8), 4.4),
    ]

    var body: some View {
        AmbientTimeline(isAnimating: isAnimating) { t in
            ZStack(alignment: .topLeading) {
                Circle()
                    .fill(OnboardingArt.mirrorDisc)
                    .frame(width: Self.disc, height: Self.disc)
                    // 46 and 16 keep the grid's proportions while fitting
                    // inside the disc: three tiles and two gaps make 170,
                    // comfortably inside 232's inscribed square.
                    .overlay(AppTileGrid(tile: 46, gap: 16))
                    .position(Self.centre)

                ForEach(Array(Self.habits.enumerated()), id: \.offset) { _, habit in
                    habitView(habit, t: t)
                }
            }
            .frame(width: Self.box.width, height: Self.box.height)
        }
        .accessibilityElement()
        .accessibilityLabel("Your apps held inside the mirror, with doomscrolling, dopamine "
                            + "addiction and brain rot breaking up against it")
    }

    @ViewBuilder
    private func habitView(_ habit: (text: String, at: CGPoint, tilt: Double,
                                     start: CGSize, delay: Double),
                           t: Double?) -> some View {
        let frame = OnboardingMotion.habitFrame(t, delay: habit.delay)

        ZStack {
            Text(habit.text)
                .font(OnboardingArt.pillFont)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Capsule().fill(OnboardingArt.ghostFill))
                .rotationEffect(.degrees(habit.tilt))
                .scaleEffect(frame.pillScale)
                .opacity(frame.pillOpacity)

            // Six particles, alternating gold and sand, thrown outward from
            // where the pill was. They only exist for the ~0.4s after contact.
            ForEach(Array(OnboardingMotion.particleDirections.enumerated()), id: \.offset) { i, d in
                Circle()
                    .fill(i.isMultiple(of: 2) ? OnboardingArt.gold : Tokens.chip)
                    .frame(width: 6, height: 6)
                    .scaleEffect(frame.particleScale)
                    .opacity(frame.particleOpacity)
                    .offset(x: d.width * frame.particleTravel,
                            y: d.height * frame.particleTravel)
            }
        }
        // The wrapper carries the drift; the pill and its particles move
        // inside it. Splitting the two is what lets the burst happen at the
        // arrival point rather than being dragged along after it.
        .offset(x: habit.start.width * frame.drift, y: habit.start.height * frame.drift)
        .position(habit.at)
    }
}
