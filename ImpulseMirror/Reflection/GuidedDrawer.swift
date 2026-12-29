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
///   questions carry some empty space and that is the price. What it is fixed
///   at is what the script needs (0094), not one number for all of them.
/// - Back is backspace. It takes the last clause out of the field.
///
/// The drawer keeps no answers and writes nothing. Every tap goes out through
/// `onChoose`; the intercept holds the `GuidedAnswers` and re-derives the
/// draft from it.
struct GuidedDrawer: View {
    let appName: String
    let answers: GuidedAnswers
    var onChoose: (Int) -> Void
    var onBack: () -> Void
    var onDismiss: () -> Void

    /// The least it is: 10 top + 21 grabber + 48 back + 36 question + 152
    /// chips (three 44pt rows, two 10pt gaps) + 34 home indicator, and a
    /// little slack. Scaled so the whole drawer grows with Dynamic Type.
    ///
    /// Only the least (0094). The question from the notification takes a second
    /// line, which cost the fifth chip its edge, and at small type the chips do
    /// not shrink along.
    @ScaledMetric(relativeTo: .body) private var drawerHeight: CGFloat = 320

    /// Turned over to show the scroll bar, once the screen has slid in. On
    /// appearing is too early: nothing is laid out yet, and no bar shows (0094).
    @State private var barFlash = false

    private static let chipSpacing: CGFloat = 10

    var body: some View {
        ViewThatFits(in: .vertical) {
            // Nobody sees this page. It has the longest question and the most
            // chips on it, so the one over it has the same height at every
            // step, and its chips the same place.
            page {
                everyPrompt
                ZStack { ForEach(answers.script, id: \.prompt) { chips($0) } }
                    .padding(.bottom, Tokens.Space.s)
            }
            .frame(minHeight: drawerHeight, alignment: .top)
            .hidden()
            .overlay(alignment: .top) { step(questionScrolls: false) }
            // Type so large that it would be taller than the screen.
            step(questionScrolls: true)
        }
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

    @ViewBuilder private func step(questionScrolls: Bool) -> some View {
        if let question = answers.current {
            page {
                if !questionScrolls {
                    everyPrompt.hidden().overlay(alignment: .bottom) { prompt(question) }
                }
                // Scrolls only as a floor under the largest accessibility
                // sizes. At every ordinary size the flow fits and this never
                // moves, which is what keeps the drawer feeling fixed. Where
                // it does, the bar shows itself at every question: an answer
                // can be out of sight with none of the others cut (0094).
                ScrollView {
                    VStack(spacing: 0) {
                        if questionScrolls { prompt(question) }
                        chips(question)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(trigger: barFlash)
                .task(id: answers.step) {
                    guard (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
                    barFlash.toggle()
                }
            }
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            grabber
            header
            content()
        }
        .padding(.horizontal, Tokens.gutter)
        .padding(.top, 10)
        // Clears the home indicator. The background runs past it, so this is
        // the content's inset rather than the drawer's edge.
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity)
    }

    private func prompt(_ question: GuidedQuestion) -> some View {
        Text(question.promptText(appName: appName))
            .font(.amBody.weight(.semibold))
            .foregroundStyle(Tokens.textPrimary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 14)
    }

    /// As tall as the longest of them. A shorter one stands at its foot, right
    /// over the chips.
    private var everyPrompt: some View {
        ZStack { ForEach(answers.script, id: \.prompt) { prompt($0) } }
    }

    private func chips(_ question: GuidedQuestion) -> some View {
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
    /// Another back control, unseen, stands on the right, so the title sits on
    /// the drawer's centre line and not on whatever is left over after the one
    /// on the left. Where the two would run into each other, at very large
    /// type, the name is what goes (0094).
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                backControl
                Spacer(minLength: Tokens.Space.s)
                Text("Quick Reflect")
                    .font(.amLabel)
                    .foregroundStyle(Tokens.textSecondary)
                Spacer(minLength: Tokens.Space.s)
                backControl.hidden()
            }
            backControl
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
