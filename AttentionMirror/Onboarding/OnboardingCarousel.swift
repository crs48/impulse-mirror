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
        case .mirror:   "Put a mirror in front of\nany app"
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
            .padding(.horizontal, OnboardingLayout.margin)
            .padding(.vertical, Tokens.Space.l)
        }
    }
}

// MARK: - One page

/// Art in the upper half, headline beneath it. The vertical rhythm is the
/// mockups': the art's centre sits a little above the middle of the page and
/// the headline hangs below it, with the remaining space absorbed at the
/// bottom so every page's headline lands on the same line.
struct OnboardingPageView: View {
    let page: OnboardingPage

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            art
                .frame(maxHeight: 300)
            Text(page.headline)
                .font(.amDisplay)
                .foregroundStyle(Tokens.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 56)
                .accessibilityLabel(page.spokenHeadline)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, OnboardingLayout.margin)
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

/// The onboarding screens' shared measurements (0072).
enum OnboardingLayout {
    /// The side margin, 28pt, measured off the mockups — wider than
    /// `Tokens.gutter`'s 16 on purpose, and the one place in the app that
    /// departs from it. First-run screens hold one idea each and are read at
    /// arm's length, where the home screen is a dense list working to fit; the
    /// mockups let them breathe accordingly. Named here rather than repeated
    /// as a literal, so the departure is one decision rather than six.
    static let margin: CGFloat = 28
}
