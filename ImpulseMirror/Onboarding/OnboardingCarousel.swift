import SwiftUI

/// One page of the value carousel (0072). A closed enum with a case per page
/// rather than a generic "art + headline" struct: the four illustrations have
/// nothing in common structurally, and pretending otherwise would push their
/// differences into a bag of optionals.
enum OnboardingPage: Int, CaseIterable, Identifiable {
    case mirror, reflect, patterns, terms

    var id: Int { rawValue }

    /// The headline under the art. Two short lines each, centred, and the
    /// break is authored rather than left to the layout: each page breaks
    /// where its sentence turns, not where the line happened to run out.
    var headline: String {
        switch self {
        // The break is on the phrase, not where the line happened to run out
        // (Ananta, 2026-08-13): "Put a mirror" is the thing you do, "in front
        // of any app" is where. The mockup broke after "in front of", which
        // left "any app" hanging as a two-word orphan.
        // All four end in a full stop (Ananta, 2026-08-16). Two of them
        // already carried one and two did not, which is the sort of thing
        // nobody names but everybody notices. They are statements, so they
        // punctuate like statements.
        case .mirror:   "Put a mirror\nin front of any app."
        // "Reflect on your impulse", not the old "Reflect for a moment"
        // (Ananta, 2026-09-02). What was wrong was never the verb: it was that
        // four screens introducing Impulse Mirror never once said *impulse*,
        // so the name and the thing it names never met, and "for a moment"
        // described the duration of the act rather than its object. This says
        // what the intercept actually asks ("What impulse brought you to
        // Reddit just now?"), so the first real one is a recognition rather
        // than a surprise.
        //
        // It went through "Name the impulse" on the way, which is shorter and
        // says less: naming is one thing you might do with an impulse, and
        // reflecting is the thing this app is for.
        //
        // "Before", not "each time" (0094): how often it asks is theirs to set.
        case .reflect:  "Reflect on your impulse\nbefore you open it."
        // Was "Find your patterns. / Even the sneaky ones ;)" (Ananta,
        // 2026-09-02). Two lines saying one thing: the first made the claim
        // and the second only restated what kind, so naming the kind outright
        // buys the slide a whole line back.
        //
        // It must stay **two authored lines**, and not for the obvious reason:
        // set as one line this is 320pt at `.amHeadline` against the 343 a
        // 375-wide phone has between gutters, so it does fit sitting still.
        // The 23pt of margin is what kills it. `.amHeadline` is
        // `Font.system(.title2)` — a Dynamic Type style — and at the largest
        // non-accessibility size it grows about 18%, to ~378pt, past the 343.
        // With `.lineLimit(2)` that wraps rather than truncates, so the device
        // would author the break, and it would do it on some phones and type
        // sizes and not others. Broken here the long line is 223pt, which has
        // the headroom to grow.
        //
        // The wink went with it, and the warmth it carried did not leave the
        // page: it moved into the pill, which is rueful and funny in a way a
        // computed metric never was. One warm thing per slide, and it is now
        // the one in the user's own voice.
        case .patterns: "Find your\nunconscious patterns."
        // Two sentences rather than a comma splice: the second half is the
        // claim, and a full stop lets it land as one.
        //
        // Was "Your apps. / On your terms." (Ananta, 2026-09-02), which kept
        // the shape and made no claim inside it — and worse, "on your terms"
        // implied control the app does not offer. Nothing here blocks
        // anything, so the closing slide was promising the one thing a user
        // would discover to be untrue at their very first intercept.
        //
        // The replacement keeps that skeleton exactly (possessive, two beats,
        // two full stops) and fills it: what stays, then what goes. The order
        // is the argument — "Keep your apps" disarms the blocker fear first,
        // so "Break your loops" is heard as a payoff rather than a demand.
        // Reversed, it reads as a demand followed by a concession.
        //
        // Both halves are imperatives addressed to the user, which is what
        // keeps it honest: breaking the loops is *their* job, and the app's
        // whole claim is that a pattern you can see stops being automatic.
        // It also aims at the machinery rather than the person, which is the
        // line this app does not cross anywhere else — nothing is scored, no
        // reflection is ever labelled bad.
        case .terms:    "Keep your apps.\nBreak your loops."
        }
    }

    /// Read instead of the headline by VoiceOver, which would otherwise
    /// announce the authored line break as a pause mid-sentence.
    var spokenHeadline: String {
        headline.replacingOccurrences(of: "\n", with: " ")
    }

    /// The size each illustration is drawn at, measured off the mockups. The
    /// page scales the drawing to fit from here, so these are proportions
    /// rather than pixel commitments — but they must stay in step with the
    /// artwork, which lays itself out against exactly these numbers.
    var artDesignSize: CGSize {
        switch self {
        // The grid alone, square, and asked for rather than restated — it was
        // 213 × 214 when the mirror mark overhung it, and a design size that
        // disagrees with its drawing crops the drawing.
        case .mirror:   CGSize(width: AppTileGrid.defaultSpan,
                               height: AppTileGrid.defaultSpan)
        // Wide enough for the longest quote *plus its swing*: 310 of capsule
        // at an 18pt offset needs 346, and the tilt wants a little more. The
        // mockup's 281 was never enough — SF Rounded is wider than the type it
        // was drawn in, and the quote truncated on device.
        // Height: 3 capsules (36) + the closing gaps (28, 22, 16) + disc (90).
        case .reflect:  CGSize(width: 352, height: 264)
        // The graph SVG plus the gap plus the pill, added up by the drawing
        // itself. The width is the pill's, which is still the widest thing on
        // the page and is the one dimension that cannot be derived — see
        // `PatternsArt.designSize`.
        case .patterns: PatternsArt.designSize
        // Derived: the disc plus whatever room the three habit pills need to
        // sit tangent to it. Hand-written, this drifted out of step with the
        // drawing twice and cropped it.
        case .terms:    OnYourTermsArt.designSize
        }
    }
}

/// The value carousel (0072): four pages, swipe either way, dots, and a
/// capsule on the last one.
///
/// Same mechanism as `WrappedReviewView`'s deck — a horizontal `ScrollView`
/// with `.scrollTargetBehavior(.paging)` and a `scrollPosition` binding — so
/// the app has one carousel idiom rather than two.
///
/// **No Skip** (Ananta, 2026-08-13). An earlier build had one, on the research
/// that says always let people out. It does not apply here: the app does
/// nothing at all until a Mirror exists and its automation is built, so
/// skipping delivered someone to an empty home screen. The escape that *does*
/// earn its place is one step further in — "Set up later" on the Shortcuts
/// page, which is the step a person may genuinely be unable to finish now.
///
/// The page index is view state, not persisted: killed mid-carousel, resuming
/// at page one is right for four screens of reading.
struct OnboardingCarousel: View {
    /// The last page's capsule.
    var onStart: () -> Void

    @State private var page: OnboardingPage.ID?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Every loop in these illustrations is ambient — it runs on its own,
    /// forever — which is precisely what this setting is about.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var current: OnboardingPage { OnboardingPage(rawValue: page ?? 0) ?? .mirror }
    private var isLastPage: Bool { current == .terms }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                accessibleList
            } else {
                carousel
            }
        }
        .background(Tokens.surface.ignoresSafeArea())
    }

    // MARK: - Carousel

    private var carousel: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(OnboardingPage.allCases) { page in
                        // Only the page on screen animates. The LazyHStack
                        // builds its neighbours, and four illustrations each
                        // driving a per-frame timeline is three too many.
                        OnboardingPageView(page: page,
                                           isAnimating: page == current && !reduceMotion)
                            .containerRelativeFrame(.horizontal)
                            .id(page.id)
                            .scrollTransition { content, phase in
                                content
                                    .opacity(phase.isIdentity ? 1 : 0)
                                    .scaleEffect(phase.isIdentity ? 1 : 0.96)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)

            bottomBar
        }
        .onAppear { page = page ?? OnboardingPage.mirror.id }
    }

    /// Dots, and the capsule that only page four has.
    ///
    /// One fixed-height zone with the two laid out inside it, rather than a
    /// stack that grows when the capsule arrives. The height cannot change:
    /// the page above it would resize and take the headline with it, and that
    /// headline landing on the same line on every page is most of what makes
    /// the four read as one screen.
    ///
    /// So the dots move instead. On pages one to three they sit near the
    /// bottom edge, where the mockups put them; on page four they lift to make
    /// room. Without that they floated 110pt up with nothing beneath them for
    /// three quarters of the flow.
    private var bottomBar: some View {
        ZStack(alignment: .bottom) {
            if isLastPage {
                ActionStack {
                    PrimaryAction("Create Your First Mirror", action: onStart)
                }
                // It rises into place rather than fading up. This is the one
                // moment the flow asks for something, after three pages that
                // asked for nothing, and a cross-fade was too slight to read
                // as an arrival (Ananta, 2026-08-16). Asymmetric on purpose:
                // arriving is the event, leaving is not, so swiping back just
                // fades it out.
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .opacity))
            }
            PageDots(count: OnboardingPage.allCases.count, current: current.rawValue)
                .padding(.bottom, isLastPage
                         ? OnboardingLayout.capsuleZone + OnboardingLayout.dotsToCapsule
                         : OnboardingLayout.dotsToCapsule)
        }
        .frame(height: OnboardingLayout.bottomZone, alignment: .bottom)
        // `response`, not `transition`: this is the app answering the swipe
        // that landed you here, and the snappier curve is what makes the
        // capsule's arrival feel like a result rather than a dissolve.
        .motion(Motion.response, value: isLastPage)
    }

    // MARK: - Accessibility fallback

    /// At accessibility type sizes the pinned art and its two-line headlines
    /// would fight the user's setting, so the same content reads as one plain
    /// scrolling page — the move `WrappedReviewView` already makes.
    ///
    /// **The illustrations are dropped, not described.** Their labels exist for
    /// VoiceOver, where they narrate a drawing someone cannot see; rendered as
    /// body text beside the headline they caption, they would read as four
    /// paragraphs of stage direction. The headlines carry the whole argument on
    /// their own — that is what makes them headlines — and the capsule stays
    /// reachable without swiping to the end.
    private var accessibleList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.xl) {
                ForEach(OnboardingPage.allCases) { page in
                    Text(page.spokenHeadline)
                        .font(.amHeadline)
                        .foregroundStyle(Tokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PrimaryAction("Create Your First Mirror", action: onStart)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.vertical, Tokens.Space.l)
        }
    }
}

// MARK: - One page

/// Art above, headline beneath. Everything vertical is a **fraction of the
/// page**, not a point measurement, so the composition holds its proportions
/// from an iPhone mini to a Pro Max instead of drifting apart on the small one.
///
/// The fractions come from measuring the mockups (drawn at 402×874) and are
/// documented on `OnboardingLayout`. The art scales to fit its band, which is
/// what keeps each drawing's own internal proportions exactly as designed.
struct OnboardingPageView: View {
    let page: OnboardingPage
    /// Required, like the drawings' own flag. A default here is the same hole
    /// one level up: a call site that omits it renders a permanently still
    /// page and compiles without complaint.
    let isAnimating: Bool

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: h * OnboardingLayout.artTopBand)
                ScaledArt(designSize: page.artDesignSize) { art }
                    .frame(height: h * OnboardingLayout.artBand)
                Color.clear
                    .frame(height: h * OnboardingLayout.artToHeadline)
                Text(page.headline)
                    // The same voice as the intercept prompt (Ananta,
                    // 2026-08-13). Bold at a larger size read as shouting
                    // beside the rest of the app, and this is the screen that
                    // introduces a product whose whole manner is quiet.
                    .font(.amHeadline)
                    .foregroundStyle(Tokens.textPrimary)
                    .multilineTextAlignment(.center)
                    // Two lines, authored. The shrink is a floor, not a
                    // design: at the largest non-accessibility type sizes a
                    // headline would otherwise take a third line and push the
                    // art off the top. Past that range the accessibility
                    // fallback takes over entirely.
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(page.spokenHeadline)
                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width)
        }
        .padding(.horizontal, Tokens.gutter)
    }

    @ViewBuilder
    private var art: some View {
        switch page {
        case .mirror:   MirrorOnAppArt(isAnimating: isAnimating)
        case .reflect:  ReflectArt(isAnimating: isAnimating)
        // Fully static, by design: this page is the one carrying a sentence to
        // read, and something moving beside it would compete for the reading.
        case .patterns: PatternsArt()
        case .terms:    OnYourTermsArt(isAnimating: isAnimating)
        }
    }
}

// MARK: - Layout

/// The onboarding screens' shared measurements (0072), taken off the mockups.
///
/// The vertical ones are **fractions of the page height**, because the
/// mockups are one screen size and the app runs on several. Fixed points made
/// the first build read correctly at 402×874 and awkwardly at 375×812, which
/// is the whole reason this enum has numbers in it.
enum OnboardingLayout {
    /// Where content starts on a screen with no navigation bar (the picker and
    /// the Shortcuts guide). `Tokens.Space.xl`, which is the same step the
    /// intercept puts between its header and its question — the app's only
    /// other full-screen surface without a bar.
    ///
    /// It exists because these screens had **no top padding at all** and hugged
    /// the safe area, which reads as broken next to every other screen, all of
    /// which sit under a navigation bar. The mockups put the title 49pt below
    /// the inset; 34 is the token, and matching the app beats matching the
    /// mockup to the pixel (Ananta, 2026-08-13).
    ///
    /// 0072 briefly had a 28pt side margin here too, taken off the mockups.
    /// It is gone: onboarding uses `Tokens.gutter` like everything else. One
    /// gutter was 0060's whole point, and the wider one made these screens
    /// read as belonging to a different app.
    static let topInset: CGFloat = Tokens.Space.xl

    // The three bands above the headline, as fractions of the page.
    //
    // `artBand` is sized to just hold the tallest drawing at 1:1 rather than
    // being generously oversized — the art is **bottom-aligned** in it, so
    // spare band height is empty space above the drawing and nothing else.
    //
    // `artTopBand` is where the ~310pt of slack goes — the page is 690 and
    // holds about 380 of drawing and words — and it took three tries to place.
    // 0.325 put the art centre at 52% of the screen and read as too much empty
    // above it; 0.18 put it at 40% and left the headline floating over 175pt
    // of nothing. This is the midpoint, and it is also where the convention
    // and the mockups both sit:
    //
    //   art centre  ~45% of screen height   (here: 46%)
    //   headline     60–70%                 (here: 65–71%)
    //
    // The rule underneath those numbers is that the drawing and the headline
    // are **one group**, so the slack splits around the pair rather than
    // between them: the 59pt above the headline has to stay far smaller than
    // the space below it, or the headline stops belonging to the art it is
    // captioning and starts floating between two voids.
    static let artTopBand: CGFloat    = 0.25
    static let artBand: CGFloat       = 0.40
    static let artToHeadline: CGFloat = 0.085

    /// The bottom chrome's height, fixed whether or not the capsule is showing.
    ///
    /// **Fixed is the whole point.** The capsule appears only on the last page,
    /// and letting the bar grow when it does would move the page area — so the
    /// headline, which lands on the same line on all four pages, would jump
    /// 60pt on the last one. Reserving the height keeps the headline still and
    /// lets the dots move instead, which is what the mockups do: low on pages
    /// one to three, lifted above the capsule on four.
    static var dotsHeight: CGFloat { PageDots.diameter }
    static let dotsToCapsule: CGFloat   = 24
    /// The capsule plus the breathing room under it. This assumes the
    /// `ActionStack` below holds **one** control: it is a `VStack` on
    /// `Space.m`, so a second would add its own height and a 16pt gap and
    /// overflow the fixed bar. If this flow ever puts a ghost under the
    /// capsule, this has to grow with it.
    static let capsuleZone: CGFloat     = Tokens.primaryHeight + 10
    static var bottomZone: CGFloat { dotsHeight + dotsToCapsule + capsuleZone }

    /// The box every illustration is scaled against: the widest design size by
    /// the tallest.
    ///
    /// One shared reference, not each drawing's own size, and the distinction
    /// matters. Scaling each art to fill the band independently made the short
    /// ones balloon — the 214-tall grid grew to fill the same space as the
    /// mirror, so page one's tiles were a third bigger than page four's, which
    /// are meant to be *smaller*. Against a shared reference all four keep the
    /// size relationships they were drawn with.
    ///
    /// Derived rather than written down: hardcoding it meant that when a
    /// drawing shrank, every illustration stayed scaled against a box nothing
    /// filled any more, quietly losing size across the whole carousel.
    static var artReference: CGSize {
        CGSize(width: OnboardingPage.allCases.map(\.artDesignSize.width).max() ?? 1,
               height: OnboardingPage.allCases.map(\.artDesignSize.height).max() ?? 1)
    }

    /// The one factor every illustration is drawn at. Pulled out of the view
    /// so it can be checked arithmetically at each device size — this layout's
    /// failure mode is silent and only visible on hardware, so a test that
    /// says "on a mini everything still fits its band" is worth more than
    /// another rendering.
    /// Capped at 1: the drawings shrink to fit a small screen but never grow
    /// past the size they were drawn at.
    ///
    /// Without the cap the scale is whatever the band happens to allow, so a
    /// drawing getting *shorter* silently enlarged every other page — page
    /// four lost 24pt of height when its habit pills were laid out, and the
    /// whole carousel would have grown 8% in response. Design sizes are the
    /// mockup's; 1:1 is the most they should ever be.
    static func artScale(availableWidth: CGFloat, bandHeight: CGFloat) -> CGFloat {
        min(availableWidth / artReference.width, bandHeight / artReference.height, 1)
    }
}

/// Draws its content at the size it was designed for, then scales it by the
/// factor that makes `OnboardingLayout.artReference` fit the space available.
///
/// Two properties, both load-bearing:
///
/// 1. **Each drawing lays out at its design size**, so its internal parts
///    cannot move relative to each other. Laid out against the live screen
///    instead, the tiles kept their 55.5pt while the gaps shrank and the mic
///    disc held still while the bubbles reflowed, and the compositions came
///    apart on a small phone.
/// 2. **The scale is shared, not per-drawing.** See `artReference` — fitting
///    each art to the band on its own inverted the sizes the four pages were
///    drawn with.
struct ScaledArt<Content: View>: View {
    let designSize: CGSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let scale = OnboardingLayout.artScale(availableWidth: geo.size.width,
                                                  bandHeight: geo.size.height)
            content()
                .frame(width: designSize.width, height: designSize.height)
                // Anchored and aligned to the **bottom**, so every drawing
                // ends on the same line and its distance to the headline is
                // constant. Centred, only the drawings' middles agreed: their
                // bottoms swung 30pt across the four pages, so the gap to the
                // words changed as you swiped while the words themselves held
                // still. The gap is what the eye tracks.
                //
                // `anchor: .bottom` matters as much as the alignment does —
                // scaling about the centre would lift the visual bottom off
                // the frame's bottom by more on a tall drawing than a short
                // one, putting a smaller version of the same drift back.
                .scaleEffect(scale, anchor: .bottom)
                .frame(width: geo.size.width, height: geo.size.height,
                       alignment: .bottom)
        }
    }
}
