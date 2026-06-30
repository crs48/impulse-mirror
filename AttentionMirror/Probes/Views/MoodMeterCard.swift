import SwiftUI

/// The flagship probe (0025): a **valence × energy** grid (the Yale "Mood Meter" /
/// Apple *State of Mind* pattern). One tap captures *two* dimensions — horizontal =
/// unpleasant↔pleasant, vertical = low↔high energy — so it answers both "mood" and
/// "energy" at once. Color-coded (unpleasant→purple, neutral→blue, pleasant→orange),
/// reduce-motion aware, with VoiceOver values.
struct MoodMeterCard: View {
    var onAnswer: (ProbeAnswer) -> Void

    private let cols = 5     // valence
    private let rows = 5     // energy (row 0 = highest energy, at the top)
    @State private var picked: (r: Int, c: Int)?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("low energy").rotationEffect(.degrees(-90)).fixedSize()
                    .font(.caption2).foregroundStyle(.secondary).frame(width: 14)
                grid
            }
            HStack {
                Text("unpleasant").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text("pleasant").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.leading, 20)
            if picked != nil {
                Button("Set how you feel") { commit() }
                    .buttonStyle(.borderedProminent)
                    .font(.system(.subheadline, design: .rounded))
            }
        }
        .sensoryFeedback(.selection, trigger: SelectionToken(picked))
    }

    private var grid: some View {
        VStack(spacing: 4) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(0..<cols, id: \.self) { c in
                        cell(r: r, c: c)
                    }
                }
            }
        }
    }

    private func cell(r: Int, c: Int) -> some View {
        let isPicked = picked.map { $0.r == r && $0.c == c } ?? false
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(color(r: r, c: c))
            .frame(height: 34)
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.primary, lineWidth: isPicked ? 2.5 : 0)
            }
            .scaleEffect(isPicked ? 1.06 : 1)
            .onTapGesture { picked = (r, c) }
            .accessibilityElement()
            .accessibilityLabel(label(r: r, c: c))
            .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { picked = (r, c) }
    }

    /// Valence 0…1 across columns; energy 0…1 up the rows (row 0 = top = highest).
    private func valence(_ c: Int) -> Double { Double(c) / Double(cols - 1) }
    private func energy(_ r: Int) -> Double { Double(rows - 1 - r) / Double(rows - 1) }

    private func color(r: Int, c: Int) -> Color {
        // hue: purple (≈0.72) at unpleasant → orange (≈0.08) at pleasant, via blue.
        let hue = 0.72 - 0.64 * valence(c)
        let sat = 0.35 + 0.30 * energy(r)
        let bri = 0.80 + 0.15 * energy(r)
        return Color(hue: hue, saturation: sat, brightness: bri)
    }

    private func label(r: Int, c: Int) -> String {
        let e = energy(r) > 0.66 ? "high energy" : energy(r) < 0.33 ? "low energy" : "medium energy"
        let v = valence(c) > 0.66 ? "pleasant" : valence(c) < 0.33 ? "unpleasant" : "neutral"
        return "\(e), \(v)"
    }

    private func commit() {
        guard let p = picked else { return }
        onAnswer(ProbeAnswer(value: valence(p.c),                 // primary = valence (drives routing)
                             text: label(r: p.r, c: p.c),
                             extras: [("mood.energy", energy(p.r))]))
    }

    /// Equatable token so `.sensoryFeedback` fires on each new selection.
    private struct SelectionToken: Equatable { let r: Int?; let c: Int?
        init(_ p: (r: Int, c: Int)?) { r = p?.r; c = p?.c } }
}
