import Foundation
import Observation

/// Everything about first-run onboarding that outlives the process (0072).
/// One flag, because the flow that ships today has one thing to remember.
///
/// **No step, deliberately.** A step earns persistence only when the flow
/// leaves the app and might not survive the trip — which is the guided
/// Shortcuts walk, and that walk is not this branch (0072, ruling 3): the
/// carousel's CTA lands on the home screen. The carousel's own page index is
/// view state, and killed mid-carousel, resuming at page one is correct for
/// eight seconds of reading. When the walk lands it brings its own
/// `String`-backed `Step` and a `setupTargetId` alongside this flag.
///
/// The key namespace is new (`firstRun.*`), not the pre-0072 `onboarding.*`
/// one. Those keys belonged to a different flow with a different vocabulary,
/// and `LegacyCleanup` removes them outright rather than carrying them across —
/// see the comment there for why nothing is worth reading over.
@MainActor
@Observable
final class OnboardingProgress {
    static let shared = OnboardingProgress()

    private static let completedKey = "firstRun.completed"

    /// Set by every exit from the flow, the CTA and Skip alike. Skipping counts
    /// as completed on purpose: re-onboarding someone who has already said no
    /// is the fastest route to an uninstall, and the developer replay plus the
    /// home screen's own "Add an app" are the recovery paths.
    var completed: Bool {
        didSet { UserDefaults.standard.set(completed, forKey: Self.completedKey) }
    }

    private init() {
        completed = UserDefaults.standard.bool(forKey: Self.completedKey)
    }

    /// The developer-panel replay (Settings → Developer → Replay Onboarding).
    func restart() { completed = false }
}
