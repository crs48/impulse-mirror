import SwiftUI

/// The "clear morning" mirror background — reserved for **mirror moments** (the
/// intercept screen, weekly-report covers), not regular screens.
///
/// DIAGNOSTIC (chat-tweaks): temporarily reduced to just the static base gradient
/// while we chase a typing/keyboard lag. The breathing golden glow (GeometryReader +
/// EllipticalGradient + repeatForever animation) is removed for now; the full version
/// is in git at commit caf76c7 and comes back once we know whether it was the cost.
struct MirrorBackground: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(hex: 0xE3F0FF), location: 0.0),   // pale sky blue
                .init(color: Color(hex: 0xFFFFFF), location: 0.52),  // pure white
                .init(color: Color(hex: 0xFFF1D6), location: 1.0),   // pale sunlit gold
            ],
            startPoint: UnitPoint(x: 0.35, y: 0),
            endPoint: UnitPoint(x: 0.65, y: 1))
        // Full-bleed to the device edges, but not under the keyboard: respecting the
        // keyboard shrinks the gradient to the visible area, so the whole blue→white→
        // gold runs above the keys instead of the gold hiding behind them. Cheap to
        // resize now that this is a plain gradient (no blur / glow / GeometryReader).
        .ignoresSafeArea(.container, edges: .all)
    }
}

extension Color {
    /// 24-bit RGB hex literal, e.g. `Color(hex: 0xFFCD6E)`. sRGB.
    init(hex: UInt, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
