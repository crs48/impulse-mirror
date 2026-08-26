import SwiftUI
import SwiftData

/// The onboarding funnel (0082, replacing 0072's three-step flow): one value
/// frame, then pick one app → try the mirror → baseline → purchase → connect.
/// Demo before money, money before automation.
///
/// Forward-only, and **resumable at every persisted step** — the flow leaves
/// the app at the purchase sheet and at Shortcuts, and iOS may kill it while
/// it is gone. `OnboardingProgress` persists the step, the choice (an app
/// name + pack id, since no `Target` exists before purchase), and the setup
/// target; the store itself persists the two expensive facts (baseline
/// answers as they commit, the `Study` row at purchase). The demo's
/// sub-screens are the deliberate exception — memory-only by the quarantine
/// rule, so a kill there resumes at the demo's first screen.
struct OnboardingHost: View {
    /// Called when onboarding is over and the app should show the home screen.
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @State private var progress = OnboardingProgress.shared
    /// One catalog per presentation, shared by every step that resolves the
    /// choice back out of `progress`.
    @State private var catalog = StudyCatalog.load()

    /// Steps come in from the trailing edge and leave by the leading one —
    /// the carousel's own gesture, continued (Ananta, 2026-08-16).
    ///
    /// **Driven by `withAnimation` at the mutation, never by `.animation` on
    /// this container** — `Motion`'s leaf rule; see 0072's host for the full
    /// argument.
    private static let step = AnyTransition.asymmetric(
        insertion: .move(edge: .trailing),
        removal: .move(edge: .leading))

    var body: some View {
        // A ZStack, so the outgoing step is still in the tree while it leaves.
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
            picker
                .transition(Self.step)
        case .demo:
            if let choice {
                OnboardingDemoStep(choice: choice) { advance(to: .baseline) }
                    .transition(Self.step)
            } else {
                recoveryPicker
            }
        case .baseline:
            if let choice {
                // WP6's survey component, stamped with the funnel's counter.
                // Persistence is the real store: answers are on disk as they
                // commit, unattached until purchase adopts them (0082
                // finding 3). "Later" skips to the paywall with whatever was
                // answered kept.
                BaselineSurveyView(questions: choice.baselineQuestions,
                                   appName: choice.appName,
                                   persistence: StudyStore.shared,
                                   eyebrow: FunnelCopy.step(3, "BASELINE"),
                                   eyebrowTint: FunnelStyle.accent,
                                   onComplete: { advance(to: .purchase) },
                                   onLater: { advance(to: .purchase) })
                    .transition(Self.step)
            } else {
                recoveryPicker
            }
        case .purchase:
            if let choice {
                OnboardingPurchaseStep(
                    choice: choice,
                    onStarted: { study, setupPending in
                        if setupPending {
                            advance(to: .setup) {
                                progress.setupTargetId = study.target?.id
                            }
                        } else {
                            // Step 5 skipped: the automation already fires
                            // for this app, the study has already begun —
                            // the sub-minute repeat purchase (0082 finding 2).
                            finish()
                        }
                    },
                    onDecline: {
                        // "Not yet. Keep exploring": onboarding completes
                        // WITHOUT a study. No logging can start — study-only
                        // semantics are structural — and the home's browse
                        // mode (WP9) is what they land on.
                        finish()
                    })
                    .transition(Self.step)
            } else {
                recoveryPicker
            }
        case .setup:
            if let target = setupTarget {
                // The 0084 connect walk, unchanged — step 5 reuses it rather
                // than rebuilding it. `onDone` is "Set up later" / "Done":
                // onboarding ends, the study stays `purchased`, and the
                // first verified fire begins it (the seam's funnel hook) —
                // the credit is never stranded.
                ShortcutSetupGuide(target: target, onDone: finish)
                    .transition(Self.step)
            } else {
                // The Target went missing between steps — a store reset. The
                // picker is the only honest recovery; a dead-end screen here
                // would be unrecoverable without deleting the app.
                recoveryPicker
            }
        }
    }

    /// The step-1 screen, shared by the normal path and every recovery: a
    /// resume whose stored choice no longer resolves (catalog rename, store
    /// reset) starts the funnel's spine over rather than dead-ending.
    private var picker: some View {
        OnboardingPickerView { choice in
            advance(to: .demo) {
                progress.recordChoice(appName: choice.appName,
                                      packId: choice.packId)
            }
        }
    }

    /// No transition: a recovery appears on the frame the step is *restored*
    /// on rather than on one the user caused. Sliding in would stage a move
    /// nobody made.
    private var recoveryPicker: some View {
        picker
    }

    /// The persisted choice, resolved against the catalog. Nil sends the
    /// step to its recovery branch.
    private var choice: StudyCatalog.Choice? {
        guard let name = progress.chosenAppName else { return nil }
        return catalog.choice(named: name)
    }

    /// Advance, in one transaction, so the step's transition plays. `also`
    /// runs inside it because a step's data must be set on the same frame it
    /// becomes current.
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
