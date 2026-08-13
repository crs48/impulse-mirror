import SwiftUI

/// One page of the value carousel (0072). A closed enum with a case per page
/// rather than a generic "art + headline" struct: the four illustrations have
/// nothing in common structurally, and pretending otherwise would push their
/// differences into a bag of optionals.
enum OnboardingPage: Int, CaseIterable, Identifiable {
    case mirror, reflect, patterns, terms

    var id: Int { rawValue }

    /// The headline under the art. Two short lines each, centred, and the
    /// break is authored rather than left to the layout: "Find your patterns."
    /// and its punchline belong on separate lines.
    var headline: String {
        switch self {
        // The break is on the phrase, not where the line happened to run out
        // (Ananta, 2026-08-13): "Put a mirror" is the thing you do, "in front
        // of any app" is where. The mockup broke after "in front of", which
        // left "any app" hanging as a two-word orphan.
        case .mirror:   "Put a mirror\nin front of any app"
        case .reflect:  "Reflect for a moment\neach time you open it"
        case .patterns: "Find your patterns.\nEven the sneaky ones ;)"
        case .terms:    "Your apps,\non your terms."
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
        case .mirror:   CGSize(width: 213, height: 214)
        // Wider than the mockup's 281. Its longest quote is 252pt; the same
        // string set in SF Rounded, which is what this app actually uses, is
        // 293 — so at 281 it truncated to "work neme…" on device. See
        // `ReflectArt`, which is built against this number.
        // 3 quotes (41) + the closing gaps (24, 18, 12) + the disc (90).
        case .reflect:  CGSize(width: 325, height: 267)
        // The graph SVG (276 × 144) + 16 + the pill (38). The width is the
        // pill's, which is the widest thing on the page.
        case .patterns: CGSize(width: 327, height: 198)
        case .terms:    CGSize(width: 239, height: 296)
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
                        OnboardingPageView(page: page)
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

            PageDots(count: OnboardingPage.allCases.count, current: current.rawValue)
                .padding(.bottom, Tokens.Space.m)

            // The flow's only capsule, and only on the last page. The slot is
            // always occupied rather than conditional, so the dots do not jump
            // up the screen as you arrive at page four.
            ActionStack {
                PrimaryAction("Create Your First Mirror", action: onStart)
                    .opacity(isLastPage ? 1 : 0)
                    .allowsHitTesting(isLastPage)
                    .accessibilityHidden(!isLastPage)
                    .motion(Motion.transition, value: isLastPage)
            }
        }
        .onAppear { page = page ?? OnboardingPage.mirror.id }
    }

    // MARK: - Accessibility fallback

    /// At accessibility type sizes the pinned art and its two-line headlines
    /// would fight the user's setting, so the same content reads as one plain
    /// scrolling page — the move `WrappedReviewView` already makes. The
    /// illustrations come along as their accessibility labels rather than as
    /// drawings, and the capsule is always reachable.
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
        case .mirror:   MirrorOnAppArt()
        case .reflect:  ReflectArt()
        case .patterns: PatternsArt()
        case .terms:    OnYourTermsArt()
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

    // The three bands above the headline. Derived from the mockups: art centre
    // at 0.49 of the page, headline top at 0.77. Whatever is left over lands
    // below the headline, which is where slack is least visible.
    static let artTopBand: CGFloat    = 0.28
    static let artBand: CGFloat       = 0.42
    static let artToHeadline: CGFloat = 0.07

    /// The box every illustration is scaled against: the widest design size
    /// (the patterns page's 327) by the tallest (the closing page's 296).
    ///
    /// One shared reference, not each drawing's own size, and the distinction
    /// matters. Scaling each art to fill the band independently made the short
    /// ones balloon — the 214-tall grid grew to fill the same space as the
    /// 296-tall mirror, so page one's tiles were a third bigger than page
    /// four's, which are meant to be *smaller*. Against a shared reference all
    /// four keep the size relationships they were drawn with.
    static let artReference = CGSize(width: 327, height: 296)

    /// The one factor every illustration is drawn at. Pulled out of the view
    /// so it can be checked arithmetically at each device size — this layout's
    /// failure mode is silent and only visible on hardware, so a test that
    /// says "on a mini everything still fits its band" is worth more than
    /// another rendering.
    static func artScale(availableWidth: CGFloat, bandHeight: CGFloat) -> CGFloat {
        min(availableWidth / artReference.width, bandHeight / artReference.height)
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
                .scaleEffect(scale)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
