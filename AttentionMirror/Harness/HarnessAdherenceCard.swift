import SwiftUI

/// The harness strip in the mirror (0029): a neutral, non-judgmental reflection of how
/// pull-outs have gone for one app. Adherence is the thing research says matters — so
/// we *reflect* it, never enforce it. "Let it pass" is a fact, not a failure.
struct HarnessAdherenceCard: View {
    let sessions: [HarnessSession]

    /// Only sessions that reached a terminal state (exclude still-running + cancelled).
    private var resolved: [HarnessSession] {
        sessions.filter { $0.outcome != HarnessOutcome.armed && $0.outcome != HarnessOutcome.cancelled }
    }
    private var surfaced: Int { resolved.filter { HarnessOutcome.surfaced($0.outcome) }.count }
    private var snoozed: Int { resolved.filter { $0.outcome == HarnessOutcome.snoozed }.count }
    private var ignored: Int { resolved.filter { $0.outcome == HarnessOutcome.ignored }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                stat("Came up for air", surfaced, "figure.walk")
                stat("Asked for more", snoozed, "plus.circle")
                stat("Let it pass", ignored, "wind")
            }
            Text(summary)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var summary: String {
        let total = resolved.count
        guard total > 0 else { return "No harnesses have run yet." }
        let boxes = "\(total) harness\(total == 1 ? "" : "es")"
        if surfaced == total { return "You've set \(boxes) and came up for air every time." }
        if surfaced == 0 { return "You've set \(boxes). Coming up for air is the win — no pressure." }
        return "You've set \(boxes) and came up for air \(surfaced) of them."
    }

    private func stat(_ label: String, _ value: Int, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(2)
            Text("\(value)")
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
