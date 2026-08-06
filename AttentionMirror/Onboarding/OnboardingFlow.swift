import SwiftUI
import SwiftData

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
        .background(Tokens.surface.ignoresSafeArea())   // 0060 phase 4: first impression on the paper ground
        // The live-test reflection (fired by the real automation) must appear
        // ABOVE onboarding, so present it here rather than from the app root.
        .compatFullScreenCover(item: $router.pending) { pending in
            ReflectionContainer(kind: pending.kind,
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
        case .setup:
            if let target = setupTarget {
                // The same per-app setup+test surface used by the add-app-later flow (0031).
                AppSetupView(target: target) { onboarding.advance() }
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
                    // Pinned: a hero glyph, sized as art rather than text.
                    .font(.system(size: 52))
                    .foregroundStyle(.primary)
            }
            Text(title)
                .font(.amDisplay)
                .foregroundStyle(Tokens.textPrimary)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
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
            Text("Here's what happens when you go to open an app — type why, or hold to speak it.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, 8)
            // The real reflection UI, in demo mode: logs nothing, opens nothing.
            QuickReflectionView(target: Self.demoTarget, startedAt: Date(), surface: Surface.onboardingDemo.rawValue) {
                onContinue()
            }
        }
    }

    // A transient target purely for the demo (never inserted into the store).
    static let demoTarget = Target(displayName: "Instagram", urlScheme: "instagram://", sfSymbol: "camera", catalogKey: "instagram")
}

/// Connect the first app — the *same* add-app flow used later (0031): pick from the
/// shipped catalog, which since 0059 is the only way to track an app. We create its
/// `Target`, regenerate the per-app actions, and hand it back so the setup step can
/// teach + test it.
private struct PickAppStep: View {
    @Environment(\.modelContext) private var ctx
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

            List {
                ForEach(SchemeRegistry.grouped, id: \.category) { group in
                    Section(group.category.title) {
                        ForEach(group.entries) { entry in
                            Button { pick(entry) } label: {
                                HStack {
                                    Label(entry.name, systemImage: entry.symbol)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                // 0059 — an "Add a custom app" row lived here. The catalog above is the
                // whole offer now; see TrackedAppsView for why nothing replaced it.
            }
            .compatInsetGroupedListStyle()
        }
    }

    /// Create (or reuse) the target for a known app, then proceed to its setup.
    private func pick(_ entry: SchemeRegistry.Entry) {
        let scheme = SchemeRegistry.normalize(entry.scheme)
        if let existing = targets.first(where: { $0.urlScheme == scheme }) {
            existing.isTracked = true
            try? ctx.save()
            onPick(existing)
            return
        }
        let target = Target(displayName: entry.name, urlScheme: scheme,
                            sfSymbol: entry.symbol, catalogKey: entry.key,
                            sortOrder: targets.count)
        // 0059 — the funnel's key step, moved here from the deleted custom-app form.
        // Read before the insert, sent after the save. The event carries no app name
        // — see AnalyticsEvent.
        let isFirst = targets.isEmpty
        ctx.insert(target)
        try? ctx.save()
        if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
        onPick(target)
    }
}

private struct DoneStep: View {
    var onFinish: () -> Void
    var body: some View {
        OnboardingScaffold(
            title: "You did it.",
            subtitle: "Your first reflection is logged. Add more apps anytime — each takes about 30 seconds to connect. Open your apps like normal and Attention Mirror will quietly build a picture of your attention.",
            systemImage: "checkmark.seal.fill"
        ) {
            // 0052 — the streams 1–2 disclosure. Informative, not a consent gate:
            // these are opt-OUT on a legitimate-interest basis, so the honest thing
            // is to say so where the user will see it and name where to change it.
            // The research stream is deliberately NOT mentioned here — an Art. 9
            // ask buried in a celebration screen would not be informed consent.
            VStack(spacing: 10) {
                Text("What you write stays on your device. So we can keep the app working, it sends crash reports and anonymous counts of which screens get used — never your words. You can turn both off in Settings → Diagnostics & Data.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    UsageAnalytics.shared.send(.onboardingCompleted)
                    onFinish()
                } label: {
                    Text("See my mirror").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}
