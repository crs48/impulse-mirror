import SwiftUI

/// A **commitment dial** probe (0027) — "how sure are you?" on a five-step scale, one
/// tap. Woven at a session close (before Open / Put-it-down) to capture how deliberate
/// the choice feels — a signal a later analysis layer can trend against outcomes.
/// Immediate commit; the captured value (0…1) drives the answered-bubble meter.
struct CommitDialCard: View {
    var onAnswer: (ProbeAnswer) -> Void

    private let steps = ["Not at all", "A little", "Somewhat", "Mostly", "Certain"]
    @State private var picked: Int?

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(0..<steps.count, id: \.self) { i in
                    let isPicked = picked == i
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isPicked ? Color.accentColor : Color(.tertiarySystemFill))
                        .frame(height: 34)
                        .frame(maxWidth: .infinity)
                        .overlay(
                            Text("\(i + 1)")
                                .font(.system(.footnote, design: .rounded).weight(.semibold))
                                .foregroundStyle(isPicked ? Color.white : Color.secondary))
                        .contentShape(Rectangle())
                        .onTapGesture { pick(i) }
                        .accessibilityLabel(steps[i])
                        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { pick(i) }
                }
            }
            HStack {
                Text(steps.first ?? "").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(steps.last ?? "").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How sure, 1 to \(steps.count)")
    }

    private func pick(_ i: Int) {
        picked = i
        onAnswer(ProbeAnswer(value: Double(i + 1) / Double(steps.count), text: steps[i]))
    }
}
