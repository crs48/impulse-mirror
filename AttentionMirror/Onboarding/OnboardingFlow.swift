import SwiftUI
import SwiftData
import UIKit

/// First-run onboarding (0011): demo-first aha → pick an app → guided Shortcuts
/// setup → live test (return-detected) → celebrate → land on data.
struct OnboardingFlow: View {
    @Environment(\.modelContext) private var ctx
    @State private var onboarding = OnboardingState.shared
    @State private var router = ReflectionRouter.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.snappy, value: onboarding.step)
        }
        .task { SeedData.installIfNeeded(ctx) }   // ensure reasons + starter targets exist
        // The live-test reflection (fired by the real automation) must appear
        // ABOVE onboarding, so present it here rather than from the app root.
        .fullScreenCover(item: $router.pending) { pending in
            ReflectionContainer(targetId: pending.targetId,
                                startedAt: pending.startedAt,
                                surface: pending.surface)
        }
    }

    private var header: some View {
        HStack {
            ProgressView(value: onboarding.step.progress)
                .frame(maxWidth: 160)
            Spacer()
            if onboarding.step != .done {
                Button("Skip") { onboarding.finish() }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        switch onboarding.step {
        case .welcome:
            WelcomeStep { onboarding.advance() }
        case .demo:
            DemoStep { onboarding.advance() }
        case .pickApp:
            PickAppStep { target in
                onboarding.setupTargetId = target.id
                onboarding.advance()
            }
        case .automation:
            if let target = setupTarget {
                AutomationStep(target: target) { onboarding.advance() }
            } else { missingTarget }
        case .liveTest:
            if let target = setupTarget {
                LiveTestStep(target: target) { onboarding.advance() }
            } else { missingTarget }
        case .done:
            DoneStep { onboarding.finish() }
        }
    }

    private var setupTarget: Target? {
        guard let id = onboarding.setupTargetId else { return nil }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id }); d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private var missingTarget: some View {
        OnboardingScaffold(
            title: "Pick an app first",
            subtitle: "Let's choose which app to connect.",
            systemImage: "questionmark.circle"
        ) {
            Button("Choose an app") { onboarding.step = .pickApp }
                .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Shared scaffold

/// Common centered layout for a step: big symbol, title, subtitle, and actions.
struct OnboardingScaffold<Actions: View>: View {
    let title: String
    let subtitle: String
    var systemImage: String? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 52))
                    .foregroundStyle(.primary)
            }
            Text(title)
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            actions()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    var onContinue: () -> Void
    var body: some View {
        OnboardingScaffold(
            title: "A mirror for your attention",
            subtitle: "Before you open an app, Attention Mirror asks why. It never blocks you and never judges — it just helps you notice, then shows your patterns back to you.",
            systemImage: "sparkles"
        ) {
            Button(action: onContinue) {
                Text("Show me").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct DemoStep: View {
    var onContinue: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            Text("Here's what happens when you go to open an app — try tapping a reason.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, 8)
            // The real reflection UI, in demo mode: logs nothing, opens nothing.
            ReflectionView(target: Self.demoTarget, startedAt: Date(), surface: "onboardingDemo") {
                onContinue()
            }
        }
    }

    // A transient target purely for the demo (never inserted into the store).
    static let demoTarget = Target(displayName: "Instagram", urlScheme: "instagram://", sfSymbol: "camera")
}

private struct PickAppStep: View {
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    var onPick: (Target) -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("Connect your first app")
                .font(.system(.title, design: .rounded).weight(.bold))
                .padding(.top, 24)
            Text("Pick one to start. You can add more later.")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)

            List(targets) { target in
                Button { onPick(target) } label: {
                    HStack {
                        Label(target.displayName, systemImage: target.sfSymbol)
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }
}

private struct AutomationStep: View {
    let target: Target
    var onDone: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    Text("One-time setup for \(target.displayName)")
                        .font(.system(.headline, design: .rounded))
                    Text("iOS can't create this automation for us, so here are the exact steps. It takes about a minute.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("In the Shortcuts app") {
                    step(1, "Go to the Automation tab, tap +, then “New Automation”.")
                    step(2, "Choose “App”, set it to “Is Opened”, and pick \(target.displayName).")
                    step(3, "Tap “Run Immediately”, then Next.")
                    step(4, "Add Action → search “Reflect Before Opening” and add it.")
                    step(5, "Set that action’s App to \(target.displayName) (paste it).")
                    step(6, "Turn “Ask Before Running” OFF, then Done.")
                }
                Section {
                    Button {
                        UIPasteboard.general.string = target.displayName
                    } label: {
                        Label("Copy “\(target.displayName)”", systemImage: "doc.on.doc")
                    }
                    Button {
                        if let url = URL(string: "shortcuts://") { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                }
            }
            Button(action: onDone) {
                Text("I created it — let's test it")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color(.tertiarySystemFill)))
            Text(text)
        }
    }
}

private struct LiveTestStep: View {
    let target: Target
    var onSuccess: () -> Void

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        OnboardingScaffold(
            title: "Now open \(target.displayName)",
            subtitle: "Tap its icon on your Home Screen. Attention Mirror should pop up and ask why you're opening it. Answer, then come back here.",
            systemImage: "hand.tap"
        ) {
            VStack(spacing: 10) {
                ProgressView()
                Text("Waiting for your first reflection…")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("It worked — I see it") { checkFired() }
                    .font(.subheadline)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkFired() }
        }
    }

    private func checkFired() {
        if AutomationVerification.hasFired(targetId: target.id) { onSuccess() }
    }
}

private struct DoneStep: View {
    var onFinish: () -> Void
    var body: some View {
        OnboardingScaffold(
            title: "You did it.",
            subtitle: "Your first reflection is logged. Open your apps like normal — Attention Mirror will quietly build a picture of your attention that you can look back on anytime.",
            systemImage: "checkmark.seal.fill"
        ) {
            Button(action: onFinish) {
                Text("See my mirror").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
