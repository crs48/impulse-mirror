import SwiftUI

/// The "sit with it" pause (0005): a calm one-minute countdown. Always dismissible
/// ("Never mind"); when it completes, the reflection is logged as backed-out and the
/// flow exits. No "just open it" escape and no follow-up — a pause is a pause.
struct SitWithFlow: View {
    let appName: String
    var onLeave: () -> Void   // logged as backed-out; exit without opening

    @State private var stage: Stage
    enum Stage { case offer, timer }

    /// `startAtTimer` skips the offer interstitial and drops straight into the
    /// one-minute countdown (used when the user already chose to pause).
    init(appName: String, startAtTimer: Bool = false, onLeave: @escaping () -> Void) {
        self.appName = appName
        self.onLeave = onLeave
        _stage = State(initialValue: startAtTimer ? .timer : .offer)
    }

    var body: some View {
        VStack {
            Spacer()
            switch stage {
            case .offer: offer
            case .timer: SitWithTimer { onLeave() } onBail: { onLeave() }
            }
            Spacer()
        }
        .padding()
    }

    private var offer: some View {
        VStack(spacing: 16) {
            Image(systemName: "wind").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Want to sit with it for a minute?")
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .multilineTextAlignment(.center)
            Text("No pressure. Just a minute to notice the urge before you decide.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { stage = .timer } label: {
                Text("Okay, one minute").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            Button("Maybe another time") { onLeave() }.foregroundStyle(.secondary)
        }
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
