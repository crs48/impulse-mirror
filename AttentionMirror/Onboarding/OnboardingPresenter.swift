import Foundation
import Observation

/// Re-entry into onboarding from inside a running app (0072) — today, only the
/// developer panel's replay.
///
/// It exists because the app root resolves `OnboardingGate` **once**, at launch,
/// into a `@State`. That is deliberate: a root that re-evaluated the gate on
/// every body pass would flip out from under the user the moment the flow
/// created its first `Target`. The cost of resolving once is that nothing can
/// re-enter the flow afterwards, and a replay that needs a relaunch to take
/// effect is a replay nobody uses.
///
/// So: one observable the root also watches. Three lines, and the launch path
/// stays free of an extra observation.
@MainActor
@Observable
final class OnboardingPresenter {
    static let shared = OnboardingPresenter()
    private init() {}

    /// Bumped to ask the root to show onboarding again. A counter rather than a
    /// `Bool`: the root owns the showing/hidden state, and a second replay while
    /// the flow is already open must still register as a request rather than
    /// being swallowed as "already true".
    private(set) var replayRequests = 0

    func present() { replayRequests += 1 }
}
