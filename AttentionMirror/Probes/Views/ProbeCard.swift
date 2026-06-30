import SwiftUI

/// What a probe answer carries (0025): a primary normalized value (drives any
/// tree value-routing), an optional label, and optional *extra* signals (e.g. the
/// mood meter logs both valence and energy).
struct ProbeAnswer {
    var value: Double?                               // primary, normalized 0…1
    var text: String?                                // a label
    var extras: [(key: String, value: Double)] = []  // additional signals
}

/// One interactive probe module, **inline in the chat** like `FeelingRow` /
/// `BreatherCard` (0025). Tap-only, glassy, always skippable, "just information".
/// Switches over `ProbeKind` to the right widget (the `CheckInView` pattern).
struct ProbeCard: View {
    let probe: Probe
    var onAnswer: (ProbeAnswer) -> Void
    var onSkip: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(probe.prompt)
                .font(.system(.subheadline, design: .rounded).weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
            widget
            HStack {
                Button("Skip", action: onSkip)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Skip — no judgment")
                Spacer()
                Text("Just information.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var widget: some View {
        switch probe.kind {
        case .moodMeter:     MoodMeterCard(onAnswer: onAnswer)
        case .energyBattery: EnergyBatteryCard(onAnswer: onAnswer)
        case .slider:        SliderProbeCard(signalKey: probe.signalKey, onAnswer: onAnswer)
        case .socialBattery: SocialBatteryCard(onAnswer: onAnswer)
        case .emoji:         EmojiProbe(onAnswer: onAnswer)
        }
    }
}

/// A light emoji scale (the same palette as the close feeling tap), used when a probe
/// asks for a coarse mood in one tap.
struct EmojiProbe: View {
    var onAnswer: (ProbeAnswer) -> Void

    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(CheckInCatalog.moodEmojis.enumerated()), id: \.offset) { idx, emoji in
                Button {
                    let v = Double(idx) / Double(max(CheckInCatalog.moodEmojis.count - 1, 1))
                    onAnswer(ProbeAnswer(value: v, text: emoji))
                } label: {
                    Text(emoji).font(.title)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Feeling \(emoji)")
            }
        }
    }
}
