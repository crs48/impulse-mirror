import SwiftUI

/// The guided reflection's input surface (0071). **It is a keyboard.**
///
/// That is the whole design, and every decision below follows from it. The
/// first sketch put the question at the top of the intercept and the chips at
/// the bottom, and the owner's note killed it in one line: there are then
/// always two things changing, the top of the screen and the bottom. Any
/// layout that gives the guided flow its own screen has that problem, because
/// a question and its answers are two regions of one display.
///
/// So the guided flow does not get a screen. It gets the keyboard's job and
/// the keyboard's manners:
///
/// - It rises over the mic row and the Skip action, the same real estate the
///   system keyboard takes, and swiping it down puts them back.
/// - **The screen behind it blurs** (Ananta, 2026-08-12). This was argued the
///   other way first, and the argument is still true on its own terms: the
///   field above is where the sentence assembles a clause at a time, and a
///   backdrop puts the one thing worth watching out of focus. It was
///   overruled, and the decision is a taste call that a phone settles better
///   than a paragraph does. `QuickReflectionView.backdropBlur` is the single
///   number, and Reduce Transparency already routes around it to a flat wash.
///   The consequence to keep in mind if it stays: the backdrop is not
///   hit-testable, so this drawer is modal, and Back and the swipe are the
///   only ways out of it.
/// - It separates from the ground by being a raised card, which is `Card`'s
///   existing recipe: `surfaceRaised`, `cardRadius` on the top corners, and
///   the per-appearance shadow token that is simply zero at night.
/// - **Fixed height.** A keyboard does not resize itself per key. Holding the
///   height means the chips land on the same pixels at every step and the top
///   edge never moves under the thumb, which is the same invariant
///   `ActionStack` exists to protect for the primary button. The two-chip
///   questions carry some empty space and that is the price.
/// - Back is backspace. It takes the last clause out of the field.
///
/// The drawer owns no state and writes nothing. Every tap goes out through
/// `onChoose`; the intercept holds the `GuidedAnswers` and re-derives the
/// draft from it.
struct GuidedDrawer: View {
    let appName: String
    let answers: GuidedAnswers
    var onChoose: (Int) -> Void
    var onBack: () -> Void
    var onDismiss: () -> Void

    /// Tall enough for the longest question in the script (five chips over
    /// three rows) plus its furniture. Scaled so the whole drawer grows with
    /// Dynamic Type rather than clipping at the large accessibility sizes;
    /// past the point where even that is not enough, the chips scroll.
    /// 10 top + 21 grabber + 48 back + 36 question + 152 chips (three 44pt
    /// rows, two 10pt gaps) + 34 home indicator, and a little slack. Pinned
    /// by the `guided-drawer` golden, which was how the first number was
    /// caught cutting the fifth chip in half.
    @ScaledMetric(relativeTo: .body) private var drawerHeight: CGFloat = 320

    private static let chipSpacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            grabber
            header
            if let question = answers.current {
                Text(question.promptText(appName: appName))
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 14)

                // Scrolls only as a floor under the largest accessibility
                // sizes. At every ordinary size the flow fits and this never
                // moves, which is what keeps the drawer feeling fixed.
                ScrollView {
                    ChipFlow(spacing: Self.chipSpacing) {
                        ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                            Chip(option.label, isSelected: answers.chosen[answers.step] == index) {
                                Haptics.impact(.light)
                                onChoose(index)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.gutter)
        .padding(.top, 10)
        // Clears the home indicator. The background below runs past it, so
        // this is the content's inset rather than the drawer's edge.
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity)
        .frame(height: drawerHeight, alignment: .top)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: Tokens.cardRadius,
                                   bottomLeadingRadius: 0,
                                   bottomTrailingRadius: 0,
                                   topTrailingRadius: Tokens.cardRadius,
                                   style: .continuous)
                .fill(Tokens.surfaceRaised)
                .shadow(color: Tokens.cardShadow,
                        radius: Tokens.cardShadowRadius,
                        y: -Tokens.cardShadowY)
                .ignoresSafeArea(edges: .bottom)
        )
        // Swipe it away, like a keyboard. Whatever was answered stays in the
        // field: this is a dismissal, not a discard, and the words are real.
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { if $0.translation.height > 40 { onDismiss() } }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quick Reflect")
    }

    private var grabber: some View {
        Capsule()
            .fill(Tokens.divider)
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)
            .accessibilityHidden(true)
    }

    /// Back on the left, the drawer's name in the middle.
    ///
    /// Centred in a `ZStack` rather than laid out in the `HStack`, so the
    /// title sits on the drawer's centre line and not on whatever is left over
    /// after the back control — which would shift it the moment that control's
    /// label changed length under Dynamic Type.
    ///
    /// **"Quick Reflect"** (Ananta, 2026-08-12). This was first shipped as "A
    /// few questions", on the reasoning that `QuickReflectionView` already
    /// owns the word "quick" and naming a third of a screen after the whole
    /// screen makes every later conversation about this code ambiguous. Two
    /// things were wrong with that. It read like a customer-research survey,
    /// which is the one register this app cannot afford at the moment someone
    /// is reaching for Instagram at midnight. And the collision is backwards
    /// anyway: from the user's side the mic and the keyboard are the *normal*
    /// reflection and this is the quick one, so the name belongs here. The
    /// type name is what is now slightly off, and a type is free to be renamed
    /// later; copy on a screen is not free to be wrong today.
    private var header: some View {
        ZStack {
            Text("Quick Reflect")
                .font(.amLabel)
                .foregroundStyle(Tokens.textSecondary)
            HStack(spacing: 0) {
                backControl
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 4)
    }

    /// One control, two meanings, one word. Mid-script it steps back a
    /// question and drops the clause that question added; on the first
    /// question there is nothing to drop, so it closes the drawer and puts the
    /// mic back. Both are "back" from where the user is standing.
    private var backControl: some View {
        Button(action: onBack) {
            HStack(spacing: 2) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                Text("Back")
                    .font(.amBody)
            }
            .foregroundStyle(Tokens.textTertiary)
            .frame(height: Tokens.secondaryHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(answers.canGoBack ? "Back, and undo the last answer" : "Close the questions")
    }
}

/// Left-aligned wrapping flow. The chips are sized to their labels, so a
/// five-option question becomes a shape you scan rather than a list you read;
/// an `HStack` would clip and a `VStack` would turn every question into a
/// menu.
private struct ChipFlow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = rows(subviews, maxWidth: maxWidth)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
