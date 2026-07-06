import SwiftUI

/// A "social battery" probe (0025) — one tap to say whether you're alone, with one
/// person, or in a group right now. Captured as 0 / 0.5 / 1 so it correlates with
/// reaching (e.g. solo + low energy → a scroll). Segments, immediate commit, haptic.
struct SocialBatteryCard: View {
    var onAnswer: (ProbeAnswer) -> Void

    private struct Option: Identifiable { let id = UUID(); let label: String; let symbol: String; let value: Double }
    private let options = [
        Option(label: "Alone",      symbol: "person",        value: 0.0),
        Option(label: "One person", symbol: "person.2",      value: 0.5),
        Option(label: "A group",    symbol: "person.3",      value: 1.0),
    ]
    @State private var lastValue: Double?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options) { opt in
                Button { pick(opt) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: opt.symbol).font(.title3)
                        Text(opt.label).font(.system(.footnote, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(opt.label)
            }
        }
        .sensoryFeedback(.selection, trigger: lastValue)
    }

    private func pick(_ opt: Option) {
        lastValue = opt.value
        onAnswer(ProbeAnswer(value: opt.value, text: opt.label))
    }
}
