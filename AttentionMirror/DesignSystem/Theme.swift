import SwiftUI

/// Neutral, native, content-first styling (0005). Grayscale-leaning, system
/// materials, SF Rounded for the friendly-but-calm voice. Kept intentionally
/// small for the MVP.
enum Theme {
    static let corner: CGFloat = 14

    static func title(_ text: String) -> some View {
        Text(text).font(.system(.title2, design: .rounded).weight(.semibold))
    }

    static func prompt(_ text: String) -> some View {
        Text(text).font(.system(.headline, design: .rounded))
    }
}

extension View {
    /// Standard padded card surface for content-layer elements.
    func contentCard() -> some View {
        self
            .padding()
            .background(Color.platformSecondaryBackground, in: RoundedRectangle(cornerRadius: Theme.corner))
    }
}
