import SwiftUI

/// A **breathing pacer** probe (0027) — a mini in-line breather (cousin of
/// [`BreatherCard`]) that paces three slow breaths with an expanding ring, then logs
/// that you took them. Less a "reading" than a tiny urge-surfing intervention woven
/// into a tree close. One tap (**Done**) commits at any point (μEMA); the animation is
/// optional guidance and is skipped under Reduce Motion.
struct BreathPacerCard: View {
    var onAnswer: (ProbeAnswer) -> Void
    var onSkip: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let totalBreaths = 3
    @State private var scale: CGFloat = 0.6
    @State private var phase = "Breathe in…"
    @State private var count = 0
    @State private var done = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.12)).frame(width: 128, height: 128)
                Circle().fill(Color.accentColor.opacity(0.30))
                    .frame(width: 128, height: 128)
                    .scaleEffect(reduceMotion ? 0.85 : scale)
                Text(done ? "✓" : phase)
                    .font(.system(.callout, design: .rounded).weight(.medium))
            }
            .frame(height: 136)
            Text(done ? "Nice — three breaths." : "Breath \(min(count + 1, totalBreaths)) of \(totalBreaths)")
                .font(.caption).foregroundStyle(.secondary)
            if !done {
                Button("Done") { commit() }
                    .buttonStyle(.borderedProminent)
                    .font(.system(.subheadline, design: .rounded))
            }
        }
        .task { if !reduceMotion { await run() } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Breathing pacer — three slow breaths, then Done")
    }

    private func run() async {
        for i in 0..<totalBreaths {
            if Task.isCancelled || done { return }
            count = i
            phase = "Breathe in…"
            withAnimation(.easeInOut(duration: 4)) { scale = 1.0 }
            try? await Task.sleep(for: .seconds(4))
            if Task.isCancelled || done { return }
            phase = "Breathe out…"
            withAnimation(.easeInOut(duration: 4)) { scale = 0.6 }
            try? await Task.sleep(for: .seconds(4))
        }
        commit()
    }

    private func commit() {
        guard !done else { return }
        done = true
        onAnswer(ProbeAnswer(value: 1, text: "\(totalBreaths) breaths"))
    }
}
