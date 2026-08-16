import SwiftUI
import SwiftData

/// First-run onboarding (0072): the value carousel, the first Mirror, and the
/// Shortcuts automation that makes it real.
///
/// Three steps, forward-only, and **resumable** — the last one sends the user
/// out to Shortcuts to build an automation by hand, and iOS may kill the app
/// while they are gone. `OnboardingProgress` persists where they were and
/// which Mirror they were setting up.
///
/// The live test the exploration designed — "now open Reddit", waiting on
/// `AutomationVerification.hasFired` — is deliberately not here yet (Ananta,
/// 2026-08-13): it is not in the mockups, and it is a screen worth designing
/// rather than improvising. Opening Shortcuts finishes onboarding for now.
struct OnboardingHost: View {
    /// Called when onboarding is over and the app should show the home screen.
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @State private var progress = OnboardingProgress.shared

    var body: some View {
        // No `.motion` here. It was attached to `content`, which is an entire
        // screen — a paging carousel or a card of rows — and `Motion`'s own
        // documentation says to attach at the leaf that animates, never a
        // container, since an implicit animation propagates through the whole
        // subtree. Steps replace each other outright; there is nothing here a
        // cross-fade of two full screens improves.
        content
    }

    @ViewBuilder
    private var content: some View {
        switch progress.step {
        case .carousel:
            OnboardingCarousel { progress.advance(to: .pickApp) }
        case .pickApp:
            OnboardingPickerView { target in
                progress.setupTargetId = target.id
                progress.advance(to: .setup)
            }
        case .setup:
            if let target = setupTarget {
                // No untrack row here: onboarding is where the Mirror is being
                // made, and offering to remove it in the same breath is the
                // add-a-mirror sheet's job, not this one's.
                ShortcutSetupGuide(target: target, onDone: finish)
            } else {
                // The Mirror went missing between steps — a store reset, or a
                // relaunch after the row was deleted elsewhere. Sending them
                // back to the picker is the only honest recovery; a dead-end
                // screen here would be unrecoverable without deleting the app.
                OnboardingPickerView { target in
                    progress.setupTargetId = target.id
                }
            }
        }
    }

    private var setupTarget: Target? {
        guard let id = progress.setupTargetId else { return nil }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private func finish() {
        progress.completed = true
        UsageAnalytics.shared.send(.onboardingCompleted)
        onFinish()
    }
}
