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

    /// Steps come in from the trailing edge and leave by the leading one — the
    /// carousel's own gesture, continued (Ananta, 2026-08-16: the cut to the
    /// picker "feels like a random screen is thrown at you").
    ///
    /// A cross-fade was the obvious alternative and is the wrong one here. The
    /// four pages before this move sideways under the user's thumb, so the flow
    /// has already told them which way forward is; dissolving at the one moment
    /// they press a button says the opposite, and the button reads as leaving
    /// the flow rather than advancing it.
    ///
    /// **Driven by `withAnimation` at the mutation, never by `.animation` on
    /// this container.** `Motion`'s own documentation says to attach at the
    /// leaf: an implicit animation on a whole screen propagates through the
    /// entire subtree, and the subtree here contains four illustrations running
    /// their own per-frame timelines. An explicit transaction animates the
    /// replacement and nothing inside it.
    private static let step = AnyTransition.asymmetric(
        insertion: .move(edge: .trailing),
        removal: .move(edge: .leading))

    var body: some View {
        // A ZStack, so the outgoing step is still in the tree while it leaves.
        // Returned bare, `content` swaps outright and a transition on its
        // branches has nothing to play against.
        ZStack {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch progress.step {
        case .carousel:
            OnboardingCarousel { advance(to: .pickApp) }
                .transition(Self.step)
        case .pickApp:
            OnboardingPickerView { target in
                advance(to: .pickStyle) { progress.setupTargetId = target.id }
            }
            .transition(Self.step)
        case .pickStyle:
            // 0090 — the style is chosen here and written straight onto the
            // Mirror the previous step made. If that row went missing between
            // steps (a store reset, a relaunch after a delete) the recovery is
            // the picker's, below: there is nothing to set a style on.
            if let target = setupTarget {
                StylePickerView(app: target.displayName,
                                current: target.mirrorStyle,
                                commitTitle: "Continue",
                                showsHeader: true,
                                // A step, not a presentation: `advance` is
                                // what moves the user on from here.
                                dismissesOnCommit: false) { style in
                    target.mirrorStyle = style
                    ctx.saveRecordingFailure()
                    advance(to: .setup)
                }
                .transition(Self.step)
            } else {
                OnboardingPickerView { target in
                    withAnimation(Motion.transition) {
                        progress.setupTargetId = target.id
                    }
                }
            }
        case .setup:
            if let target = setupTarget {
                // No untrack row here: onboarding is where the Mirror is being
                // made, and offering to remove it in the same breath is the
                // add-a-mirror sheet's job, not this one's.
                ShortcutSetupGuide(target: target, onDone: finish)
                    .transition(Self.step)
            } else {
                // The Mirror went missing between steps — a store reset, or a
                // relaunch after the row was deleted elsewhere. Sending them
                // back to the picker is the only honest recovery; a dead-end
                // screen here would be unrecoverable without deleting the app.
                //
                // No transition: this is a recovery, and it appears on the
                // frame the step is *restored* on rather than on one the user
                // caused. Sliding in would stage a move nobody made.
                OnboardingPickerView { target in
                    withAnimation(Motion.transition) {
                        progress.setupTargetId = target.id
                    }
                }
            }
        }
    }

    /// Advance, in one transaction, so the step's transition plays.
    ///
    /// `also` runs inside it because the setup step needs its target set on the
    /// same frame it becomes current: written before the call it is a separate
    /// transaction, and the guide renders once against the old id.
    private func advance(to next: OnboardingProgress.Step,
                         also: (() -> Void)? = nil) {
        withAnimation(Motion.transition) {
            also?()
            progress.advance(to: next)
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
