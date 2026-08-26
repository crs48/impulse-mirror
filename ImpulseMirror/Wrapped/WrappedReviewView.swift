import SwiftUI

/// The wrapped weekly review (0045): the hero essay card first, then the
/// week's highlight cards in a paged carousel. Every card is a self-contained
/// screenshot — branding on the card, controls outside it.
struct WrappedReviewView: View {
    let deck: CardDeck
    let digest: WeeklyDigest
    /// Open the carousel on this card instead of the hero (debug affordance).
    var startAt: CardKind? = nil
    /// Who wrote this review — `StoredReview.writer`: "template", or the model
    /// id. Rendered as a DEBUG-only footer (0053) and ignored in release.
    ///
    /// It is here because a failed model call is **invisible** on this screen:
    /// `WeeklyReviewCoordinator.attempt` falls back to the template floor, and
    /// the floor's copy is good, so a broken key produces a finished-looking
    /// carousel. Without this line the only way to tell the model path ran is to
    /// read the log.
    var writer: String? = nil
    /// Present when shown as a cover (consumer entry); nil when pushed (lab).
    var onClose: (() -> Void)? = nil

    @State private var currentCardId: String?
    @State private var unlocked = false
    @State private var didMarkOpened = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase

    private var cards: [ResolvedCard] {
        deck.manifest.compactMap { entry in
            deck.copy(for: entry).map {
                ResolvedCard(entry: entry, copy: $0,
                             archetype: deck.archetype, digest: digest)
            }
        }
    }

    var body: some View {
        Group {
            if AppLock.shared.isActive && !unlocked {
                lockScreen
            } else if typeSize.isAccessibilitySize {
                accessibleList
            } else {
                carousel
            }
        }
        .background(Color.platformBackground)
        #if DEBUG
        .safeAreaInset(edge: .bottom) { writerFooter }
        #endif
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
        .navigationTitle("Your Week")
        .inlineNavigationTitle()
        // Backgrounding re-locks (0054 review).
        .onChange(of: scenePhase) { _, phase in
            if AppLock.shouldRelock(on: phase) { unlocked = false }
        }
        .onAppear { markOpenedIfShowingContent() }
        .onChange(of: unlocked) { _, isUnlocked in
            if isUnlocked { markOpenedIfShowingContent() }
        }
    }

    /// The unread dot is spent and the opened-event sent only once the cards
    /// are actually on screen (0054 review, pass 2) — never behind the lock,
    /// and never for the DEBUG lab's pushes (`onClose == nil`).
    private func markOpenedIfShowingContent() {
        guard onClose != nil, !didMarkOpened,
              !(AppLock.shared.isActive && !unlocked) else { return }
        didMarkOpened = true
        ReviewStore.shared.markViewed(deck.weekEnding)
        // 0052 — "is the weekly review ever actually opened?" is the product
        // question 0045 could not answer. A count, with no week attached.
        UsageAnalytics.shared.send(.weeklyReviewOpened)
    }

    private var lockScreen: some View {
        ContentUnavailableView {
            Label("Private", systemImage: "lock.fill")
        } description: {
            Text("Your weekly review is locked. Unlock with \(BiometricLock.uiName) to view it.")
        } actions: {
            Button("Unlock") {
                Task { unlocked = await BiometricLock.authenticate(reason: "View your weekly review") }
            }
            .buttonStyle(.borderedProminent)
        }
        // No auto-auth on appear (0054 review, pass 2): one explicit tap is
        // the honest surface.
    }

    #if DEBUG
    /// Who wrote it (0053). Orange for the template floor, because on this
    /// screen "the offline fallback ran" is the finding, not the default —
    /// outside the lab, where the template is a deliberate arm and the label is
    /// just information.
    @ViewBuilder private var writerFooter: some View {
        if let writer {
            Text(writer == "template" ? "written by: template (model path did not run)"
                                      : "written by: \(writer)")
                .font(.caption2.monospaced())
                .foregroundStyle(writer == "template" ? .orange : .secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(.thinMaterial)
                .accessibilityLabel("Debug: written by \(writer)")
        }
    }
    #endif

    // MARK: - Carousel

    private var carousel: some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(cards) { card in
                        WrappedCardFace(card: card)
                            .containerRelativeFrame(.horizontal)
                            .scrollTransition { content, phase in
                                content
                                    .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                    .opacity(phase.isIdentity ? 1 : 0.7)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentCardId)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)

            pageDots
            WrappedShareBar(card: currentCard)
        }
        .padding(.vertical, 12)
        .onAppear {
            currentCardId = currentCardId ?? startAt?.rawValue ?? cards.first?.id
        }
    }

    private var currentCard: ResolvedCard? {
        cards.first { $0.id == currentCardId } ?? cards.first
    }

    /// 0072 — the shared component, adopted here so the app has one dot row.
    /// The colours move from `.primary`/`.secondary` to token ink, which is
    /// 0060's rule and is safe here: the dots sit *outside* the card, on the
    /// app's own ground, so they follow the app's appearance exactly as the
    /// system colours did. The card's pinned dark costume is unaffected.
    private var pageDots: some View {
        PageDots(count: cards.count,
                 current: cards.firstIndex { $0.id == currentCard?.id } ?? 0)
    }

    // MARK: - Accessibility fallback

    /// At accessibility type sizes the pinned-type card faces would fight the
    /// user's setting; the same content reads as a plain scrolling page.
    private var accessibleList: some View {
        List {
            ForEach(cards) { card in
                Section(card.kind == .archetype ? "Your archetype" : card.copy.title) {
                    if card.kind == .archetype {
                        Text(card.archetype.rawValue).bold()
                    }
                    Text(card.copy.caption)
                }
            }
        }
    }
}
