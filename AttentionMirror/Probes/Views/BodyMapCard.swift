import SwiftUI

/// A **body-map** probe (0027, noted as a 0025 fast-follow) — tap where you feel it.
/// The felt-sense angle (RAIN / urge-surfing, 0017) works better when you locate the
/// sensation, not just rate it. A stylised figure with tappable regions laid out
/// head-to-hands; one tap logs the region as a `body` signal (text, no numeric value).
struct BodyMapCard: View {
    var onAnswer: (ProbeAnswer) -> Void

    private struct Region: Identifiable { let id = UUID(); let name: String; let symbol: String }
    private let regions = [
        Region(name: "Head",      symbol: "brain.head.profile"),
        Region(name: "Throat",    symbol: "waveform.path"),
        Region(name: "Chest",     symbol: "heart"),
        Region(name: "Stomach",   symbol: "circle.dotted"),
        Region(name: "Shoulders", symbol: "figure.arms.open"),
        Region(name: "All over",  symbol: "figure.stand"),
    ]
    @State private var picked: UUID?

    var body: some View {
        VStack(spacing: 8) {
            ForEach(regions) { region in
                let isPicked = picked == region.id
                Button {
                    picked = region.id
                    onAnswer(ProbeAnswer(value: nil, text: region.name))
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: region.symbol).frame(width: 22)
                        Text(region.name).font(.system(.subheadline, design: .rounded))
                        Spacer()
                        if isPicked { Image(systemName: "checkmark.circle.fill") }
                    }
                    .foregroundStyle(isPicked ? Color.white : Color.primary)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .frame(maxWidth: .infinity)
                    .background(isPicked ? Color.accentColor : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(region.name)\(isPicked ? ", selected" : "")")
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
    }
}
