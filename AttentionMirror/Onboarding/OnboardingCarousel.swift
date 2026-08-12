import SwiftUI

/// One page of the value carousel (0072). A closed enum rather than a protocol
/// or a bag of optionals: there are four pages, they are authored here, and
/// the layouts differ enough that a single "title + subtitle" struct would be
/// a lie told three different ways.
enum OnboardingPage: Identifiable {
    /// One display-sized line, centered. Pages 1 and 2.
    case line(String)
    /// Two lines that land, then the wordmark. Page 3.
    case wordmark(lines: [String], mark: String)
    /// The explainer, with its steps and the flow's only capsule. Page 4.
    case howItWorks

    var id: Int {
        switch self {
        case .line(let text):        return text.hashValue
        case .wordmark(_, let mark): return mark.hashValue
        case .howItWorks:            return 0
        }
    }
}

/// One step on the "How it works" page. `symbol` is deliberately optional:
/// iconography is design's call (0061) and the three symbols are unassigned,
/// so the page renders honestly without them rather than picking three
/// placeholder glyphs that would read as decisions.
struct OnboardingStep: Identifiable {
    let id = UUID()
    let text: String
    var symbol: String?
}

/// The value carousel (0072): four pages, swipe either way, dots, a quiet Skip.
///
/// Same mechanism as `WrappedReviewView`'s deck — a horizontal `ScrollView`
/// with `.scrollTargetBehavior(.paging)` and a `scrollPosition` binding — so
/// the app has one carousel idiom rather than two. A `TabView(.page)` would
/// have brought free dots and a second way of doing this; it also fights
/// per-page logic, which is exactly what page 4 needs.
///
/// The page index is **view state, not persisted**: killed mid-carousel,
/// resuming at page one is right for eight seconds of reading.
struct OnboardingCarousel: View {
    /// Page 4's capsule. Today both exits do the same thing; they are two
    /// closures because the CTA routes into the guided walk when that lands,
    /// and Skip never will.
    var onStart: () -> Void
    var onSkip: () -> Void

    @State private var page: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The copy, in order. Steps 2 and 3 of page 4 are PLACEHOLDER (0072):
    /// step 1 is final, the other two are written to the stated intent and are
    /// the first item of the deferred phase. Do not read them as settled.
    static let pages: [OnboardingPage] = [
        .line("Your apps unlock a lot of magic."),
        .line("But also a lot of crap."),
        .wordmark(lines: ["Embrace the magic.", "Cut the crap."],
                  mark: "Attention Mirror"),
        .howItWorks,
    ]

    static let steps: [OnboardingStep] = [
        OnboardingStep(text: "Put a Mirror on any app."),
        // PLACEHOLDER (0072) — intent: the asking happens on EVERY reach for a
        // mirrored app, not once and not on a schedule.
        OnboardingStep(text: "It asks why, every time you reach for it."),
        // PLACEHOLDER (0072) — intent: a stream of consciousness becomes real
        // patterns the user can act on. The thought underneath both is "your
        // technology, your apps, on your terms".
        OnboardingStep(text: "Your words become patterns you can act on."),
    ]

    private var current: Int { page ?? 0 }
    private var isLastPage: Bool { current == Self.pages.count - 1 }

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
        VStack(spacing: Tokens.Space.m) {
            header
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(Self.pages.enumerated()), id: \.offset) { index, page in
                        OnboardingPageView(page: page, steps: Self.steps)
                            .containerRelativeFrame(.horizontal)
                            .id(index)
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

            PageDots(count: Self.pages.count, current: current)

            // The flow's only capsule, and only on the last page. Reserved
            // space rather than a conditional in the stack: appearing content
            // that shifts the dots up as you reach page 4 reads as a bug.
            ActionStack {
                PrimaryAction("Create Your First Mirror", action: onStart)
                    .opacity(isLastPage ? 1 : 0)
                    .allowsHitTesting(isLastPage)
                    .accessibilityHidden(!isLastPage)
                    .motion(Motion.transition, value: isLastPage)
            }
        }
        .onAppear { page = page ?? 0 }
    }

    /// Skip, trailing and quiet. The research is unambiguous that it must
    /// exist; the app's voice means it does not shout. `SecondaryAction`'s
    /// sentence case is deliberate — the Title Case rule (0067) is the
    /// capsule's alone.
    private var header: some View {
        HStack {
            Spacer()
            SecondaryAction("Skip", action: onSkip)
                .frame(maxWidth: 88)
        }
        .padding(.horizontal, Tokens.gutter)
    }

    // MARK: - Accessibility fallback

    /// At accessibility type sizes the pinned page layouts would fight the
    /// user's setting, so the same content reads as one plain scrolling page —
    /// the move `WrappedReviewView` already makes. The CTA comes along: a
    /// screen-reader user who cannot reach it is dead-ended at install.
    private var accessibleList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.l) {
                ForEach(Self.pages) { page in
                    OnboardingPageView(page: page, steps: Self.steps, stacked: true)
                }
                PrimaryAction("Create Your First Mirror", action: onStart)
                SecondaryAction("Skip", action: onSkip)
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.vertical, Tokens.Space.l)
        }
    }
}

// MARK: - Pages

/// One page's layout. `stacked` renders the same content for the accessibility
/// fallback: leading-aligned, no vertical centering, no reserved space.
struct OnboardingPageView: View {
    let page: OnboardingPage
    let steps: [OnboardingStep]
    var stacked = false

    var body: some View {
        switch page {
        case .line(let text):
            centered {
                Text(text)
                    .font(.amDisplay)
                    .foregroundStyle(Tokens.textPrimary)
            }
        case .wordmark(let lines, let mark):
            centered {
                VStack(spacing: Tokens.Space.s) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .font(.amDisplay)
                            .foregroundStyle(Tokens.textPrimary)
                    }
                    Text(mark)
                        .font(.amDisplay)
                        .foregroundStyle(Tokens.textSecondary)
                        .padding(.top, Tokens.Space.m)
                }
            }
        case .howItWorks:
            howItWorks
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            if !stacked { Spacer() }
            Text("How it works")
                .font(.amDisplay)
                .foregroundStyle(Tokens.textPrimary)
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                ForEach(steps) { step in
                    stepRow(step)
                }
            }
            if !stacked { Spacer() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.gutter)
    }

    private func stepRow(_ step: OnboardingStep) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.m) {
            // The symbol slot holds its width whether or not a glyph is
            // assigned, so filling the three in later does not re-flow the
            // page it was designed against.
            Group {
                if let symbol = step.symbol {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(Tokens.textPrimary)
                } else {
                    Color.clear
                }
            }
            .frame(width: 30, height: 30)
            Text(step.text)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if stacked {
            content()
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack {
                Spacer()
                content()
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(.horizontal, Tokens.gutter)
        }
    }
}
