import SwiftUI

/// First-run onboarding (0072). Today it hosts one thing — the value carousel —
/// and both of its exits land on the home screen.
///
/// It exists as a host rather than the carousel being presented directly
/// because the flow gains a second half: the app picker, the guided Shortcuts
/// walk, and the live test (0072, deferred). Those need a persisted step, and
/// this is where that machine will live. Keeping the seam now costs one small
/// view and means the later work does not have to rewrite the app root.
///
/// **The two exits are two call sites on purpose.** They do the same thing
/// today, and they will not: `finish(.created)` routes into the guided walk
/// once it exists, while `finish(.skipped)` always goes straight home.
struct OnboardingHost: View {
    /// Called when onboarding is over and the app should show the home screen.
    var onFinish: () -> Void

    var body: some View {
        OnboardingCarousel(
            onStart: { finish() },
            onSkip: { finish() }
        )
    }

    /// Both exits mark onboarding complete. Skipping counts: re-onboarding
    /// someone who has already said no is the fastest route to an uninstall,
    /// and the home screen plus the developer replay are the recovery paths.
    private func finish() {
        OnboardingProgress.shared.completed = true
        UsageAnalytics.shared.send(.onboardingCompleted)
        onFinish()
    }
}
