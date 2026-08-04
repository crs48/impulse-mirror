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
struct SectionIndexBar: View {
    let letters: [String]
    /// Called with a letter as the finger passes it, not only on lift: the
    /// scrubbing *is* the feedback, so the list has to move continuously.
    let onSelect: (String) -> Void

    @State private var active: String?

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    Text(letter)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Tokens.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let step = geo.size.height / CGFloat(max(letters.count, 1))
                        let i = min(max(Int(value.location.y / step), 0), letters.count - 1)
                        let letter = letters[i]
                        guard letter != active else { return }
                        active = letter
                        #if canImport(UIKit)
                        UISelectionFeedbackGenerator().selectionChanged()
                        #endif
                        onSelect(letter)
                    }
                    .onEnded { _ in active = nil }
            )
        }
        .frame(width: 22)
        .accessibilityHidden(true)   // the list itself is the accessible surface
    }
}
