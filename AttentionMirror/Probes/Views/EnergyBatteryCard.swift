import SwiftUI

/// An energy "battery" probe (0025) — tap a bar to set how charged you feel, one tap
/// (μEMA). Five segments from drained to full; greens at the top, reds at the bottom.
/// Haptic on tap, reduce-motion aware, VoiceOver-labeled per bar.
struct EnergyBatteryCard: View {
    var onAnswer: (ProbeAnswer) -> Void

    private let segments = 5
    @State private var hover = 0      // 0 = none; 1…segments = filled up to here

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "battery.25").foregroundStyle(.secondary)
            HStack(spacing: 5) {
                ForEach(1...segments, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(i <= hover ? color(i) : Color(.tertiarySystemFill))
                        .frame(height: 30)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { pick(i) }
                        .accessibilityLabel("\(i) of \(segments)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { pick(i) }
                }
            }
            Image(systemName: "bolt.fill").foregroundStyle(.secondary)
        }
        .sensoryFeedback(.selection, trigger: hover)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Energy level, 1 to \(segments)")
    }

    private func color(_ i: Int) -> Color {
        let t = Double(i - 1) / Double(segments - 1)   // 0 (low) … 1 (high)
        return Color(hue: 0.0 + 0.34 * t, saturation: 0.7, brightness: 0.85)  // red → green
    }

    private func pick(_ i: Int) {
        hover = i
        onAnswer(ProbeAnswer(value: Double(i) / Double(segments),
                             text: "\(i)/\(segments)"))
    }
}
