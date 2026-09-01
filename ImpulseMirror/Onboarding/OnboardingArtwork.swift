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
    /// 55.5 and 22.5 are the mockup's own measures. Exposed so the mirror pane
    /// can be sized to a tile exactly.
    static let defaultTile: CGFloat = 55.5
    static let defaultGap: CGFloat = 22.5

    /// Three tiles and two gaps — the opening page's whole design box.
    /// `OnboardingPage.artDesignSize` reads this rather than restating 211.5,
    /// because a design size that disagrees with its drawing crops it, and this
    /// file has already lost a drawing that way twice.
    static var defaultSpan: CGFloat { defaultTile * 3 + defaultGap * 2 }

    var tile: CGFloat = defaultTile
    var gap: CGFloat = defaultGap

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

    /// No highlighted state any more: the opening page marked its chosen tile
    /// with a permanent outline until 2026-08-14, and the mirror pane replaced
    /// it. The pane has to arrive on an *ordinary* grid for the landing to
    /// read, so nothing may distinguish that tile before it lands.
    private func tileView(_ t: OnboardingArt.Tile) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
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
    }
}

// MARK: - Page 1 — put a mirror in front of any app

/// The grid, and a mirror being set down on one of the apps. Design box
/// 211.5 square — the grid's own size, since the pane sits flush inside a tile.
///
/// A home screen with a mirror on one of the apps, and light crossing it now
/// and then. Everything about the pane is *additive* — it has no fill, so the
/// app keeps its full colour underneath. It must never read as the app dimming
/// or being switched off.
struct MirrorOnAppArt: View {
    /// No default, deliberately. This was `= false`, and when the opening
    /// page briefly had no animation the call site was changed to
    /// `MirrorOnAppArt()`; re-adding the animation here left that call site
    /// untouched, so the page silently rendered its still frame and the sheen
    /// never ran. A required argument turns that into a compile error.
    let isAnimating: Bool

    var body: some View {
        AmbientTimeline(isAnimating: isAnimating) { t in
            AppTileGrid()
                // Centred, and the mirrored tile is the middle one, so the
                // pane sits flush on it without any positioning arithmetic.
                .overlay(alignment: .center) {
                    MirrorPane(size: AppTileGrid.defaultTile,
                               sheen: OnboardingMotion.mirrorSheen(t))
                }
        }
        .accessibilityElement()
        .accessibilityLabel("A grid of apps, with a mirror over one of them")
    }
}

/// The pane: a rimmed sheet of glass exactly the size and corner of a tile.
///
/// No fill — the rim and the sheen are the whole thing, which is what keeps
/// the app beneath fully visible. The rim is `onChip` rather than
/// `textPrimary` for the reason the tile glyphs are: the tiles keep their
/// pastels at night, so an ink that inverted to bone would vanish on them.
private struct MirrorPane: View {
    let size: CGFloat
    /// Where the light is, or `nil` when none is crossing.
    let sheen: CGFloat?

    /// The tile's own corner, so the pane is flush rather than nearly flush.
    private var corner: CGFloat { size * 0.28 }

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .overlay {
                if let sheen {
                    // Every number here is the one the approved sheen had.
                    // 0.054 × 55.5 is its 3pt blur, and 1.4 + 0.4 is its 1.8
                    // travel, so pulling the drawing out into `MirrorSheen`
                    // left this page's render untouched. Keep it that way.
                    MirrorSheen(span: size, position: sheen,
                                tint: OnboardingArt.sheen,
                                widthRatio: 0.4, profile: .solid)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Tokens.onChip, lineWidth: 2)
            )
    }
}

/// The light crossing a mirror. Drawn once, worn by both of them: the pane on
/// the opening page and the disc on the closing one (Ananta, 2026-08-16, who
/// asked for the second — the disc was reading as a plate rather than as
/// glass). The caller clips it to its own shape and supplies the position.
///
/// **Everything scales with the span**, including the blur. Written as a fixed
/// 3pt — which is what the tile-sized pane shipped with — the same sheen on the
/// 232pt disc is a hard white bar, and a hard white bar is not light. The
/// ratios below are that pane's proportions, kept: 0.054 × 55.5 is the 3 it had.
///
/// ## The two profiles, and why they are not the same
///
/// The geometry is shared — travel, tilt, and the blur ratio are one piece of
/// arithmetic — but the band's *falloff* is per-mirror, and deliberately so.
///
/// The pane is `.solid`: a flat band with blurred sides. That is the sheen that
/// was designed and approved on the opening page, and it is not to be quietly
/// improved (Ananta, 2026-08-16). It works there because a blurred solid has a
/// body, and on a 55pt pane a body is exactly one small bright glance.
///
/// The disc is `.feathered`, because a body is what went wrong at 232pt: a
/// plateau at full strength reads as *an animation*, a shape passing over the
/// drawing, rather than as a surface being glossy. Clear to peak to clear, with
/// the peak reached at one point and nowhere else, is a highlight instead of a
/// thing that moved across.
///
/// That gradient is the one in the app that earns its keep. The register
/// everywhere else is flat fills and hard edges, and softness normally reads as
/// weakness — but this is a drawing *of* a reflection, and a reflection the
/// size of the disc cannot have an edge.
// Internal, not private, since 0078: the connect guide's diagram is the third
// wearer — same glint, same profile rules, so the app keeps exactly one way
// of saying "this is glass".
struct MirrorSheen: View {
    /// How the band falls away at its sides.
    enum Profile { case solid, feathered }

    /// The width of the mirror this is crossing.
    let span: CGFloat
    /// 0 to 1, where the light has got to.
    let position: CGFloat
    /// How strong the light is, which depends entirely on what it is crossing:
    /// `OnboardingArt.sheen` over the pane's pastel tiles, `discGlint` over the
    /// disc's fill. Required rather than defaulted, for the reason on
    /// `MirrorOnAppArt.isAnimating` — a default here would silently give the
    /// next mirror the wrong one.
    let tint: Color
    /// How much of the span the band covers. The pane keeps the narrow 0.4 it
    /// has always had; the disc takes a much broader one, because breadth is
    /// most of what separates a glossy surface from a searchlight. A wide, weak
    /// band is felt; a narrow, bright one is watched.
    let widthRatio: CGFloat
    let profile: Profile

    /// The blur exists to hide the `.solid` band's two hard sides. A feathered
    /// band has no sides to hide, so the same radius is softening something
    /// that is already soft — and stacking the two is most of why the disc's
    /// light went from aggressive to invisible with nothing in between
    /// (Ananta, 2026-08-16). It keeps a little, to smooth the corners the tilt
    /// puts on the band's ends.
    private var blur: CGFloat {
        span * (profile == .solid ? 0.054 : 0.02)
    }

    private var style: AnyShapeStyle {
        switch profile {
        case .solid:
            return AnyShapeStyle(tint)
        case .feathered:
            return AnyShapeStyle(LinearGradient(
                stops: [
                    .init(color: tint.opacity(0), location: 0),
                    .init(color: tint, location: 0.5),
                    .init(color: tint.opacity(0), location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            ))
        }
    }

    var body: some View {
        Rectangle()
            .fill(style)
            .frame(width: span * widthRatio, height: span * 1.4)
            .blur(radius: blur)
            .rotationEffect(.degrees(14))
            // Travels from fully clear of one edge to fully clear of the
            // other, so no sweep starts or ends on screen. The band is wider
            // than it was, so the travel has to grow with it or the light
            // would still be on screen at the ends of its own sweep.
            .offset(x: (position - 0.5) * span * (1.4 + widthRatio))
    }
}

// MARK: - Page 2 — reflect for a moment

/// Three overheard reasons, staggered, above the mic disc they were spoken
/// into. The words are the product's actual voice: unedited, unflattering, and
/// in the first person. Design box 281 × 279.
struct ReflectArt: View {
    /// Required, not defaulted — see `MirrorOnAppArt.isAnimating`.
    let isAnimating: Bool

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
        ("\u{201C}wondering if Sam posted\u{201D}",             -40,  3.5, 3.4, 0.0),
        ("\u{201C}watching some content while I wait\u{201D}",   18, -3.0, 4.1, 0.9),
        ("\u{201C}gotta check on my work nemesis\u{201D}",       -6,  1.0, 3.7, 1.8),
    ]

    // There were three twinkling gold sparks here, and they are gone (Ananta,
    // 2026-08-14: "random dots"). The animation spec asked for three; the
    // mockup has exactly **one**, faint, and I placed the other two by eye.
    // Three dots with no relationship to the drawing read as noise however
    // gently they breathe — the fault was never the animation, which is why
    // calming it did not help. The one in the mockup is not worth restoring
    // alone either: at this size it is a speck.

    /// What VoiceOver hears instead of the drawing. Derived, so editing a
    /// quote edits this too.
    static var spokenDescription: String {
        let said = quotes
            .map { $0.text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{201C}\u{201D}")) }
            .joined(separator: ", ")
        return "Spoken reasons travelling toward a microphone: \(said)"
    }

    /// Padding either side of a quote, inside its capsule.
    static let bubbleInset: CGFloat = 18

    /// Gaps between the quotes, closing up as they near the disc — the visual
    /// equivalent of arriving. Widened with the yellow, which needs more room
    /// around it than white did.
    static let quoteGaps: [CGFloat] = [28, 22, 16]

    /// Neither dimension is the mockup's any more, and both moved for reasons
    /// worth keeping.
    ///
    /// **Width.** The mockup's longest quote is 252pt; the same string set in
    /// SF Rounded, which is what this app actually uses, is 293 — the box was
    /// 281 and it truncated to "work neme…" on device. It has grown again for
    /// "watching some content while I wait" at 310.
    ///
    /// **Height.** Slimmer capsules and wider gaps between them (Ananta,
    /// 2026-08-14: crowded once the capsules went yellow). Yellow is heavier
    /// than white, and this drawing was the one filling its band almost
    /// exactly — 267 of 271 on a 13 mini — so it had no air around it either.
    /// 36 + 28 + 36 + 22 + 36 + 16 + 90 makes 264.
    static let bubbleHeight: CGFloat = 36
    static let disc: CGFloat = 90
    /// How far the widest arc reaches either side of the disc's centre.
    static let arcReach: CGFloat = 108

    /// Where everything lands inside the design box. The stack computes this
    /// implicitly; stating it lets the tests check the drawing does not
    /// overlap itself, which is otherwise only visible on a device.
    static func layout(in box: CGSize) -> (capsules: [CGRect], disc: CGRect, arcs: CGRect) {
        let centre = box.width / 2
        var y: CGFloat = 0
        var capsules: [CGRect] = []
        for (quote, gap) in zip(quotes, quoteGaps) {
            let width = quoteWidth(quote.text)
            capsules.append(CGRect(x: centre + quote.offset - width / 2, y: y,
                                   width: width, height: bubbleHeight))
            y += bubbleHeight + gap
        }
        let discRect = CGRect(x: centre - disc / 2, y: y, width: disc, height: disc)
        return (capsules, discRect,
                CGRect(x: centre - arcReach, y: discRect.midY - arcReach,
                       width: arcReach * 2, height: arcReach * 2))
    }

    /// A capsule's width for the layout above. Measured on the same pinned
    /// font the drawing uses, so it cannot drift from what is rendered.
    static func quoteWidth(_ text: String) -> CGFloat {
        #if canImport(UIKit)
        let base = UIFont.systemFont(ofSize: 17, weight: .regular)
        let font = base.fontDescriptor.withDesign(.rounded)
            .map { UIFont(descriptor: $0, size: 17) } ?? base
        return (text as NSString).size(withAttributes: [.font: font]).width + bubbleInset * 2
        #else
        return 0
        #endif
    }

    var body: some View {
        AmbientTimeline(isAnimating: isAnimating) { t in
            ZStack(alignment: .bottom) {
                // Behind the quotes, deliberately. The arcs reach up past the
                // disc and into the lowest bubble; drawn in front they struck
                // through its words. Static, per the spec — the breathing is
                // the mic's halos, and moving both would be a busy screen.
                arcs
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
        // Built from `quotes`, never restated. Typed out by hand it said
        // "videos while I wait I guess" for a while after that quote became
        // "watching some content while I wait" — VoiceOver reading copy that
        // was no longer on the screen.
        .accessibilityLabel(Self.spokenDescription)
    }

    private func bubble(_ text: String, offset: CGFloat, tilt: Double) -> some View {
        Text(text)
            // `onChip`, not `textPrimary` (Ananta, 2026-08-14). The capsules
            // are the tile yellow now, and that yellow is pinned across both
            // appearances like every tint here — so bone text would sit on a
            // pale yellow ground at night and disappear. Same rule the tiles
            // and the sand chip follow.
            .font(OnboardingArt.quoteFont)
            .foregroundStyle(Tokens.onChip)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Self.bubbleInset)
            .frame(height: Self.bubbleHeight)
            .background(
                Capsule().fill(OnboardingArt.Tint.yellow)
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

    /// One ripple per cycle, with silence after it.
    ///
    /// The spec asked for two filled halo layers half a cycle apart, breathing
    /// continuously. Built, that read as a muddy shadow under the disc
    /// (Ananta, 2026-08-14): a filled shape fading out has no edge, and two of
    /// them overlapping means one is always mid-fade. A single hairline ring
    /// that clears completely before the next begins gives the crisp start the
    /// continuous version could never have.
    private func micDisc(_ t: Double?) -> some View {
        ZStack {
            let ring = OnboardingMotion.micRipple(t)
            Circle()
                .stroke(OnboardingArt.arc, lineWidth: ring.lineWidth)
                // Blurred in proportion to its own thickness, so the band
                // stays soft-edged at every size instead of sharpening as it
                // thins out.
                .blur(radius: ring.lineWidth * 0.55)
                .frame(width: Self.disc, height: Self.disc)
                .scaleEffect(ring.scale)
                .opacity(ring.opacity)
            // No shadow. The mockup's mic sits flat on the ground — sampled,
            // and there is no darkening under it at all — and the one I had
            // added read as haze around the disc rather than lift under it.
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
    // mask. The two files differ by **two** substitutions: the ink, `#1d1d1f`
    // for `#f4f1ea`, which is exactly the pair `Tokens.chartPrimary` resolves
    // to; and the gold, which lifts at night so it still reads as the yellow
    // the first two pages carry (see `OnboardingArt.gold`). On a redraw, drop
    // in the new SVG and regenerate the dark one:
    //
    //     sed -e 's/#1d1d1f/#f4f1ea/g' -e 's/#c9a227/#edd79a/g' \\
    //         pattern-graph.svg > pattern-graph-dark.svg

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
    static let pillHeight: CGFloat = 38
    private static let stackSpacing: CGFloat = 16

    /// The page's design box, height derived from the three things stacked in
    /// it rather than written down beside them.
    ///
    /// The **width** cannot be: it is the pill's, and the pill is as wide as
    /// `insight` renders in SF Rounded, which only UIKit can measure and only
    /// at runtime. So it stays a measured constant, guarded by
    /// `testTheInsightPillFitsThePatternsPageBox` — which is the arrangement
    /// this number has always had, now with the two derivable dimensions
    /// actually derived.
    static var designSize: CGSize {
        CGSize(width: 327, height: graph.height + stackSpacing + pillHeight)
    }

    var body: some View {
        VStack(spacing: Self.stackSpacing) {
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
                .frame(height: Self.pillHeight)
                .background(Capsule().fill(OnboardingArt.insightFill))
                // 2.5, which is the lens arc's `stroke-width` in the SVG right
                // above it — the two are the same gold drawn the same way, and
                // now at the same weight (Ananta, 2026-08-16: the outline did
                // not look like the drawing).
                //
                // It was 1.5, and thinness is half of why. A hairline
                // antialiases into what is behind it from both sides, leaving a
                // core barely half a point wide at full strength, while the
                // caught dots are solid discs. The other half was the fill it
                // blended with; see `OnboardingArt.insightFill`. Both halves
                // are about weight and ground, so anything that ever "fixes"
                // this by picking a lighter gold has misdiagnosed it, and will
                // put a third yellow on a page built around having one.
                .overlay(Capsule().strokeBorder(OnboardingArt.gold, lineWidth: 2.5))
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
/// rest off. They share one cycle, evenly spaced around it, so there is
/// exactly one burst per third of a cycle and never two at once — 1.8s apart
/// at the current 5.4s cycle. The numbers live on `OnboardingMotion`; this
/// paragraph said 6.6 and 2.2 for two days after the cycle was quickened,
/// which is why it now says neither.
///
/// The disc carries the opening page's light. A bare sand circle was reading
/// as a plate the apps sit on, and this page's whole claim is that it is the
/// mirror doing the holding (Ananta, 2026-08-16).
///
/// It briefly wore the pane's rim as well, and lost it — first at night, then
/// everywhere. A ring is a drawn edge; what actually reads as glass is light
/// crossing a surface, and having both meant the edge got looked at instead.
///
/// Same drawing as the pane, its own clock: see `OnboardingMotion.discSheen`.
/// The pane's 3.8s rhythm on a page that is already bursting a pill every 1.8s
/// was too much, and the light is the part that can afford to be rare — it now
/// sweeps once every seven bursts, through the gap between two of them.
struct OnYourTermsArt: View {
    /// Required, not defaulted — see `MirrorOnAppArt.isAnimating`.
    let isAnimating: Bool

    static let disc: CGFloat = 232
    static let pillHeight: CGFloat = 38
    /// Padding either side of a habit's words, inside its capsule.
    ///
    /// Named because **three** things have to agree on it: the drawing, the
    /// pinned widths in `habits`, and the test that proves those widths are
    /// what the font actually produces. That test measured the text and added
    /// its own `28` — so changing this padding left the widths wrong and the
    /// test green, and every contact point on this page is arithmetic on those
    /// widths.
    static let pillInset: CGFloat = 14

    /// The grid held inside the mirror — the mockup's own measures.
    ///
    /// The difference from the 46 / 16 I first used matters more than the
    /// numbers suggest. That made a 170pt grid, and the inscribed square of a
    /// 232pt circle is 164: the corner tiles pushed past the disc's widest
    /// span, so the circle looked stuffed rather than holding something
    /// (Ananta, 2026-08-14: "a little bit tight"). At 151.5 there is real
    /// ground between the grid and the rim, which is what makes it read as
    /// held.
    static let innerTile: CGFloat = 39.5
    static let innerGap: CGFloat = 16.5
    static var innerGridSpan: CGFloat { innerTile * 3 + innerGap * 2 }

    /// One habit coming at the mirror.
    struct Habit {
        let text: String
        /// The capsule's width: the text at `OnboardingArt.pillFont` plus 14
        /// either side. Pinned rather than measured at layout time because the
        /// contact geometry below is arithmetic on it, and arithmetic on a
        /// number SwiftUI computes later is arithmetic you cannot test.
        /// `OnboardingFlowTests` checks each against the real font.
        let width: CGFloat
        /// Where it sits around the disc: degrees, 0 = right, clockwise.
        let angle: Double
        let tilt: Double
        /// How far outside its contact point it starts, along the same ray.
        let approach: CGFloat
        // No `delay`. It is the habit's position in this list, spread over the
        // cycle by `OnboardingMotion.burstDelay` — carried here as a literal it
        // went stale the moment the cycle was shortened.
    }

    static let habits: [Habit] = [
        Habit(text: "doomscroll",         width: 92.2,  angle: -39.5, tilt: -4,
              approach: 14),
        Habit(text: "dopamine addiction", width: 142.5, angle: 90,    tilt: 5,
              approach: 16),
        Habit(text: "brain rot",          width: 76.6,  angle: -142,  tilt: -6,
              approach: 12),
    ]

    /// How far a pill's centre sits from the disc centre at the moment it
    /// bursts: exactly far enough that its **nearest edge** grazes the circle.
    ///
    /// Placing the pills by eye put their centres near the circle's edge, which
    /// meant the leading half had already crossed well inside before the burst
    /// fired — the pill looked like it went *through* the mirror and then
    /// exploded (Ananta, 2026-08-14). Contact is when the first part touches.
    ///
    /// A capsule is every point within `b` of its spine, so its nearest point
    /// to the disc centre is `distance(centre, spine) - b`. Tangency is
    /// therefore: **the spine sits at `radius + b` from the disc centre.**
    ///
    /// The first version of this used the capsule's support function —
    /// the boundary distance in the direction of travel — and it is wrong,
    /// by up to 4pt here. That measures the boundary along the line through
    /// the capsule's own centre, which is only the closest point when the
    /// capsule is broadside. Every one of these arrives at an angle.
    ///
    /// Two cases, and both occur on this screen:
    ///
    /// - The perpendicular foot lands **on** the spine, so the nearest point
    ///   is the middle of a long edge. "dopamine addiction" comes in almost
    ///   broadside and meets the circle this way.
    /// - The foot falls **past the end**, so the nearest point is an end cap.
    ///   "doomscroll" and "brain rot" arrive at enough of an angle for that.
    static func contactDistance(_ habit: Habit, radius: CGFloat = disc / 2) -> CGFloat {
        let b = pillHeight / 2
        let half = habit.width / 2 - b          // half the spine
        let reach = radius + b                  // where the spine must sit
        let u = unit(habit.angle)
        let axis = unit(habit.tilt)
        let alignment = min(abs(u.dx * axis.dx + u.dy * axis.dy), 1)

        // Broadside enough that the perpendicular foot is on the spine.
        let perpendicular = 1 - alignment * alignment
        if perpendicular > 0 {
            let d = reach / sqrt(perpendicular)
            if d * alignment <= half { return d }
        }
        // Otherwise the end cap is what touches: solve
        // |C - half·ê| = reach for |C|.
        let k = half * alignment
        return k + sqrt(max(reach * reach - half * half * perpendicular, 0))
    }

    static func unit(_ degrees: Double) -> CGVector {
        let r = degrees * .pi / 180
        return CGVector(dx: cos(r), dy: sin(r))
    }

    /// A habit's centre relative to the disc's, at the moment of contact.
    static func contactOffset(_ habit: Habit) -> CGSize {
        let u = unit(habit.angle)
        let d = contactDistance(habit)
        return CGSize(width: u.dx * d, height: u.dy * d)
    }

    /// **Where it actually touched** — the point on the circle, not the pill's
    /// middle. Relative to the disc centre, like `contactOffset`.
    ///
    /// The particles burst from here now (Ananta, 2026-08-16). They used to
    /// throw from the pill's centre, which for "dopamine addiction" is 50pt
    /// back from the rim: the pill broke against the mirror and the puff
    /// happened somewhere out in the middle of the capsule, so the two did not
    /// look like the same event.
    ///
    /// `contactDistance` already places the spine at `radius + b`, so the
    /// nearest spine point is exactly `b` outside the circle. Walk in from
    /// there along its own ray and you are on the rim.
    static func burstOffset(_ habit: Habit, radius: CGFloat = disc / 2) -> CGSize {
        let c = contactOffset(habit)
        let axis = unit(habit.tilt)
        let half = habit.width / 2 - pillHeight / 2

        // The point on the spine nearest the disc centre: project the centre
        // onto the spine's line, then clamp to the segment. Clamping is what
        // makes this an end cap when the pill arrives at an angle, and the
        // middle of a long edge when it comes in broadside.
        let t = min(max(-(c.width * axis.dx + c.height * axis.dy), -half), half)
        let p = CGPoint(x: c.width + t * axis.dx, y: c.height + t * axis.dy)

        let length = sqrt(p.x * p.x + p.y * p.y)
        guard length > 0 else { return c }
        return CGSize(width: p.x / length * radius, height: p.y / length * radius)
    }

    /// The design box: the disc plus whatever room the pills need around it,
    /// derived rather than written down. Hand-maintained, it drifts out of step
    /// with the content — twice already on this screen — and the drawing
    /// silently crops.
    static var designSize: CGSize { bounds.size }
    /// Where the disc's centre falls inside that box.
    static var discCentre: CGPoint {
        CGPoint(x: -bounds.origin.x, y: -bounds.origin.y)
    }

    private static var bounds: CGRect {
        var rect = CGRect(x: -disc / 2, y: -disc / 2, width: disc, height: disc)
        for habit in habits {
            let o = contactOffset(habit)
            rect = rect.union(CGRect(x: o.width - habit.width / 2,
                                     y: o.height - pillHeight / 2,
                                     width: habit.width, height: pillHeight))
        }
        return rect
    }

    var body: some View {
        AmbientTimeline(isAnimating: isAnimating) { t in
            ZStack(alignment: .topLeading) {
                Circle()
                    .fill(OnboardingArt.mirrorDisc)
                    .frame(width: Self.disc, height: Self.disc)
                    .overlay(AppTileGrid(tile: Self.innerTile, gap: Self.innerGap))
                    // Above the grid, not below it. On paper the disc is
                    // near-white already, so white light on the sand alone is
                    // almost nothing — what makes the sweep read by day is the
                    // pastel tiles it crosses, exactly as on the opening page.
                    .overlay {
                        if let sheen = OnboardingMotion.discSheen(t) {
                            MirrorSheen(span: Self.disc, position: sheen,
                                        tint: OnboardingArt.discGlint,
                                        widthRatio: 0.7, profile: .feathered)
                        }
                    }
                    .clipShape(Circle())
                    // No rim, in either appearance. It was added to say
                    // "mirror" and the sheen turned out to say it better: a
                    // ring is a drawn edge, and the thing that reads as glass
                    // is light moving over a surface. Dropped at night first,
                    // then by day too (Ananta, 2026-08-16).
                    .position(Self.discCentre)

                ForEach(Array(Self.habits.enumerated()), id: \.offset) { index, habit in
                    habitView(habit, index: index, t: t)
                }
            }
            .frame(width: Self.designSize.width, height: Self.designSize.height)
        }
        .accessibilityElement()
        .accessibilityLabel("Your apps held inside the mirror, with doomscrolling, dopamine "
                            + "addiction and brain rot breaking up against it")
    }

    @ViewBuilder
    private func habitView(_ habit: Habit, index: Int, t: Double?) -> some View {
        let frame = OnboardingMotion.habitFrame(t, index: index, of: Self.habits.count)
        let contact = Self.contactOffset(habit)
        let burst = Self.burstOffset(habit)
        let u = Self.unit(habit.angle)

        ZStack {
            Text(habit.text)
                .font(OnboardingArt.pillFont)
                // `textPrimary`, as the insight pill on page 3 has: the two are
                // the same object at the same size, and they now read the same
                // way. It was `textSecondary` — ink600 at 60% — which was
                // pitched against a softer screen, and once the disc gained a
                // rim it was the faintest thing left on the page (Ananta,
                // 2026-08-16).
                //
                // The pills do not lose anything by being legible. What makes
                // them read as *leaving* is `ghostFill` — flat and grey where
                // page 2's quotes are butter — and the fact that they burst.
                // That was never the job of the text.
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Self.pillInset)
                .frame(height: Self.pillHeight)
                .background(Capsule().fill(OnboardingArt.ghostFill))
                .rotationEffect(.degrees(habit.tilt))
                .scaleEffect(frame.pillScale)
                .opacity(frame.pillOpacity)

            // Six particles, alternating gold and sand, thrown outward from the
            // point where the pill met the circle. They only exist for the
            // ~0.4s after contact.
            //
            // Shifted off the pill's centre and onto the rim: this ZStack is
            // positioned at the capsule's centre, so the particles carry the
            // difference between that and `burstOffset`.
            ZStack {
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
            .offset(x: burst.width - contact.width,
                    y: burst.height - contact.height)
        }
        // The wrapper carries the drift; the pill and its particles move
        // inside it. Splitting the two is what lets the burst happen at the
        // arrival point rather than being dragged along after it. The drift
        // runs along the same ray the pill sits on, so it always comes
        // straight in at the circle rather than sliding across it.
        .offset(x: u.dx * habit.approach * frame.drift,
                y: u.dy * habit.approach * frame.drift)
        .position(x: Self.discCentre.x + contact.width,
                  y: Self.discCentre.y + contact.height)
    }
}
