import SwiftUI

/// A 0…1 slider probe (0025) — used for hydration and hunger (and any generic
/// intensity). Drag, then "Set"; the emoji endpoints give it flavor. VoiceOver reads
/// it as an adjustable percentage; haptic ticks as it crosses tenths.
struct SliderProbeCard: View {
    let signalKey: String
    var onAnswer: (ProbeAnswer) -> Void

    @State private var level: Double = 0.5

    private var ends: (low: String, high: String) {
        switch signalKey {
        case "hydration": return ("🏜️", "💧")
        case "hunger":    return ("🍽️", "😋")
        default:          return ("◔", "●")
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(ends.low)
                Slider(value: $level, in: 0...1)
                    .accessibilityLabel(signalKey)
                    .accessibilityValue("\(Int(level * 100)) percent")
                Text(ends.high)
            }
            Button("Set") { onAnswer(ProbeAnswer(value: level, text: "\(Int(level * 100))%")) }
                .buttonStyle(.borderedProminent)
                .font(.system(.subheadline, design: .rounded))
        }
        .sensoryFeedback(.selection, trigger: Int(level * 10))
    }
}
