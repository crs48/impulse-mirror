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
/// - **Nothing behind it is dimmed or blurred.** You never blur the document
///   behind a keyboard: the field above is precisely what the user is meant to
///   be watching, because that is where their sentence is being typed. (Also:
///   softness is a foreign material in this app. A scrim would be the wrong
///   answer even if the field were empty.)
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
            backControl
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
        .accessibilityLabel("Guided reflection")
    }

    private var grabber: some View {
        Capsule()
            .fill(Tokens.divider)
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)
            .accessibilityHidden(true)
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
        .padding(.bottom, 4)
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
