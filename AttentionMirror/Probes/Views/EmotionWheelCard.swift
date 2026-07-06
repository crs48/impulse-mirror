import SwiftUI

/// A Plutchik-lite **emotion wheel** probe (0027) — eight named feelings in a ring,
/// one tap. Richer than the emoji scale: it captures a *named* feeling (the label)
/// plus a valence (primary, drives routing) and an arousal (`mood.energy` extra), so
/// it feeds the same corpus as the mood meter while asking in words, not a grid.
/// One tap commits (μEMA); haptic + reduce-motion aware; each wedge is a real button.
struct EmotionWheelCard: View {
    var onAnswer: (ProbeAnswer) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// name, valence 0…1 (unpleasant→pleasant), arousal 0…1 (calm→activated).
    private struct Feeling: Identifiable {
        let id = UUID(); let name: String; let valence: Double; let arousal: Double
    }
    // Ordered around the ring so neighbours feel related (clockwise from top).
    private let feelings = [
        Feeling(name: "Excited", valence: 0.85, arousal: 0.90),
        Feeling(name: "Happy",   valence: 0.92, arousal: 0.55),
        Feeling(name: "Calm",    valence: 0.72, arousal: 0.15),
        Feeling(name: "Tired",   valence: 0.38, arousal: 0.12),
        Feeling(name: "Sad",     valence: 0.15, arousal: 0.28),
        Feeling(name: "Lonely",  valence: 0.22, arousal: 0.40),
        Feeling(name: "Anxious", valence: 0.20, arousal: 0.82),
        Feeling(name: "Restless", valence: 0.40, arousal: 0.78),
    ]
    @State private var picked: UUID?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = side / 2 - 34
            ZStack {
                Image(systemName: "heart.fill")
                    .font(.title3).foregroundStyle(.secondary.opacity(0.5))
                ForEach(Array(feelings.enumerated()), id: \.element.id) { idx, f in
                    let angle = Angle.degrees(-90 + Double(idx) / Double(feelings.count) * 360)
                    wedge(f)
                        .position(x: side / 2 + radius * cos(angle.radians),
                                  y: side / 2 + radius * sin(angle.radians))
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 230)
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func wedge(_ f: Feeling) -> some View {
        let isPicked = picked == f.id
        return Button {
            picked = f.id
            onAnswer(ProbeAnswer(value: f.valence, text: f.name,
                                 extras: [("mood.energy", f.arousal)]))
        } label: {
            Text(f.name)
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(color(f), in: Capsule())
                .overlay(Capsule().strokeBorder(.primary, lineWidth: isPicked ? 2 : 0))
                .scaleEffect(isPicked && !reduceMotion ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(f.name)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }

    /// Hue purple (unpleasant) → orange (pleasant), brightened by arousal (matches
    /// the mood meter's palette so the two "mood" widgets read consistently).
    private func color(_ f: Feeling) -> Color {
        Color(hue: 0.72 - 0.64 * f.valence, saturation: 0.55, brightness: 0.55 + 0.30 * f.arousal)
    }
}
