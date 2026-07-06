import SwiftUI

/// A playful **this-or-that** probe (0027) — two big cards, one tap. A fast, low-stakes
/// fork ("Wired ↔ Tired") that reads as a game, not a survey. Captures the pick as a
/// binary signal: `value` 0 (left) or 1 (right) with the chosen label as text. The two
/// labels come from `Probe.options`; falls back to a generic pair if unset.
struct ThisOrThatCard: View {
    let options: [String]
    var onAnswer: (ProbeAnswer) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Int?

    private var pair: (String, String) {
        options.count >= 2 ? (options[0], options[1]) : ("This", "That")
    }

    var body: some View {
        HStack(spacing: 12) {
            option(pair.0, index: 0)
            Text("or").font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
            option(pair.1, index: 1)
        }
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func option(_ label: String, index: Int) -> some View {
        let isPicked = picked == index
        return Button {
            picked = index
            onAnswer(ProbeAnswer(value: Double(index), text: label))
        } label: {
            Text(label)
                .font(.system(.headline, design: .rounded).weight(.semibold))
                .foregroundStyle(isPicked ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(isPicked ? Color.accentColor : Color.platformSecondaryBackground,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.primary.opacity(isPicked ? 0 : 0.08), lineWidth: 1))
                .scaleEffect(isPicked && !reduceMotion ? 1.03 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }
}
