import SwiftUI

/// The "sit with it" pause (0005): a calm one-minute countdown. Always dismissible
/// ("Never mind"); both backing out and the timer completing call `onLeave`. No
/// "just open it" escape and no follow-up — a pause is a pause.
struct SitWithFlow: View {
    var onLeave: () -> Void

    var body: some View {
        VStack {
            Spacer()
            SitWithTimer { onLeave() } onBail: { onLeave() }
            Spacer()
        }
        .padding()
    }
}

/// A calm one-minute countdown ring. Always dismissible; soft haptic at the end.
struct SitWithTimer: View {
    var onDone: () -> Void
    var onBail: () -> Void
    private let seconds = 60

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { ctx in
            let elapsed = ctx.date.timeIntervalSince(start)
            let p = min(1, elapsed / Double(seconds))
            VStack(spacing: 24) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 8)
                    Circle().trim(from: 0, to: reduceMotion ? 1 : 1 - p)
                        .stroke(.primary, style: .init(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(max(0, seconds - Int(elapsed)))")
                        .font(.system(size: 48, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 180, height: 180)

                Button("Never mind") { onBail() }.foregroundStyle(.secondary)
            }
            .sensoryFeedback(.success, trigger: p >= 1)
            .onChange(of: p >= 1) { _, done in if done { onDone() } }
        }
    }
}
