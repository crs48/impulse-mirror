import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The App Library's letter rail (0061): tap a letter to jump, or drag down it
/// to scrub. Sits over the trailing edge of a scrolling list.
///
/// Built by hand because `List`'s section index is a UIKit affordance with no
/// SwiftUI equivalent, and this list is a `ScrollView` — it needs cards, which
/// `List` will not give without fighting its row chrome.
///
/// Getting it to feel like the real one took four fixes, each of which is the
/// difference between "a column of letters" and "an index":
///
/// 1. **A haptic that arrives on time.** Constructing a
///    `UISelectionFeedbackGenerator` per event and firing it immediately is the
///    common way to get haptics that arrive late or not at all — the engine has
///    to spin up first. This used to be a single hand-prepared instance kept
///    warm between letters; 0067 moved it to `.sensoryFeedback`, which owns the
///    generator's lifecycle (preparation included) and compiles on the Mac
///    target without a `#if`. The requirement is unchanged: the tap must land
///    on the letter, not after it.
/// 2. **A touch target far wider than the letters.** The rail *reads* as ~22pt
///    of text; it *responds* across 44, because a thumb on the edge of a phone
///    is not precise and Apple's is not either.
/// 3. **The active letter is emphasised** while scrubbing, so the rail
///    confirms where the finger is rather than leaving the list to do it.
/// 4. **Vertical inset.** Spanning the full height put the first and last
///    letters under the navigation bar and the home indicator, where they
///    could be seen but not comfortably hit.
struct SectionIndexBar: View {
    let letters: [String]
    /// Called as the finger passes a letter, not only on lift: the scrubbing
    /// *is* the feedback, so the list has to move continuously.
    let onSelect: (String) -> Void

    @State private var active: String?

    /// Visual width of the letters. The gesture area is wider — see below.
    private static let railWidth: CGFloat = 22
    private static let touchWidth: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    Text(letter)
                        .font(.system(size: 11, weight: active == letter ? .bold : .semibold))
                        .foregroundStyle(active == letter ? Tokens.textPrimary : Tokens.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: Self.railWidth)
            .frame(maxWidth: .infinity, alignment: .trailing)
            // The whole 44pt column takes the touch, not just the glyphs.
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in select(at: value.location.y, in: geo.size.height) }
                    .onEnded { _ in active = nil }
            )
        }
        // 0067 — one selection tap per letter crossed, declarative. The
        // closure form, not the plain one: `active` also goes nil when the
        // finger lifts, and a tap on release is a letter the user never
        // crossed.
        .sensoryFeedback(trigger: active) { _, new in
            new == nil ? nil : Motion.Feedback.picked
        }
        .frame(width: Self.touchWidth)
        .padding(.vertical, Tokens.Space.l)
        .accessibilityHidden(true)   // the list itself is the accessible surface
    }

    /// Map a y position to a letter. Clamped rather than ignored outside the
    /// bounds: dragging past the last letter should pin to it, the way pulling
    /// past the end of any scrubber does, not silently stop responding.
    private func select(at y: CGFloat, in height: CGFloat) {
        guard !letters.isEmpty, height > 0 else { return }
        let step = height / CGFloat(letters.count)
        let index = min(max(Int(y / step), 0), letters.count - 1)
        let letter = letters[index]
        guard letter != active else { return }
        active = letter   // the .sensoryFeedback above rides this change
        onSelect(letter)
    }
}
