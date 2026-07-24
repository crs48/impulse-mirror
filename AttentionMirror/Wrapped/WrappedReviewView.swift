import SwiftUI

/// The wrapped weekly review (0045): the hero essay card first, then the
/// week's highlight cards in a paged carousel. Every card is a self-contained
/// screenshot — branding on the card, controls outside it.
struct WrappedReviewView: View {
    let deck: CardDeck
    let digest: WeeklyDigest
    /// Open the carousel on this card instead of the hero (debug affordance).
    var startAt: CardKind? = nil
    /// Present when shown as a cover (consumer entry); nil when pushed (lab).
    var onClose: (() -> Void)? = nil

    @State private var currentCardId: String?
    @Environment(\.dynamicTypeSize) private var typeSize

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
            if typeSize.isAccessibilitySize {
                accessibleList
            } else {
                carousel
            }
        }
        .background(Color.platformBackground)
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
        .navigationTitle("Your week")
        .inlineNavigationTitle()
    }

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

    private var pageDots: some View {
        HStack(spacing: 7) {
            ForEach(cards) { card in
                Circle()
                    .fill(card.id == currentCard?.id ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: currentCardId)
        .accessibilityHidden(true)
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
