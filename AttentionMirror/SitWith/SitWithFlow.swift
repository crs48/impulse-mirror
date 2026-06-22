import SwiftUI

/// The playful, never-judgmental "sit with it" flow (0005): an *offer* (never a
/// gate) to pause for a minute, a calm countdown, then a curious follow-up and a
/// menu of embodied alternatives. "Just open it" is always one tap away (0001).
struct SitWithFlow: View {
    let appName: String
    var onOpen: () -> Void    // proceed to open the app
    var onLeave: () -> Void   // logged as backed-out; stay

    @State private var stage: Stage
    enum Stage { case offer, timer, followup, alternatives }

    /// `startAtTimer` skips the offer interstitial and drops straight into the
    /// one-minute countdown (used when the user already chose to pause).
    init(appName: String, startAtTimer: Bool = false,
         onOpen: @escaping () -> Void, onLeave: @escaping () -> Void) {
        self.appName = appName
        self.onOpen = onOpen
        self.onLeave = onLeave
        _stage = State(initialValue: startAtTimer ? .timer : .offer)
    }

    var body: some View {
        VStack {
            HStack {
                Spacer()
                Button { onOpen() } label: { Text("Just open it").foregroundStyle(.secondary) }
            }
            .padding()

            Spacer()
            switch stage {
            case .offer:        offer
            case .timer:        SitWithTimer { stage = .followup } onBail: { onLeave() }
            case .followup:     followup
            case .alternatives: alternatives
            }
            Spacer()
        }
        .padding()
        .interactiveDismissDisabled(false)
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

    private var followup: some View {
        VStack(spacing: 14) {
            Text("How was that?").font(.system(.title2, design: .rounded).weight(.semibold))
            Button { stage = .timer } label: { Text("Another minute").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.bordered)
            Button { stage = .alternatives } label: { Text("Try something else").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.bordered)
            Button { onLeave() } label: { Text("I'm good — done").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.borderedProminent)
        }
    }

    private let alts: [(String, String)] = [
        ("Stretch", "figure.flexibility"),
        ("Drink some water", "drop"),
        ("Step outside", "sun.max"),
        ("Go for a walk", "figure.walk"),
        ("Text a friend", "bubble.left"),
        ("Just breathe", "lungs"),
    ]

    private var alternatives: some View {
        VStack(spacing: 12) {
            Text("What does your body want?").font(.system(.title3, design: .rounded).weight(.semibold))
            ForEach(alts, id: \.0) { name, symbol in
                Button { onLeave() } label: {
                    Label(name, systemImage: symbol).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }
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
