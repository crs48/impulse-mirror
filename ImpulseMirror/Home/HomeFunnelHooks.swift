import Foundation

/// The home's two doors into surfaces WP8 owns (0083: Onboarding/ is being
/// rewritten in parallel, so the coupling is these closures and nothing
/// else — the ONE seam between the packages).
///
/// - `startStudy` opens the funnel. The default is the replay mechanism the
///   developer panel already uses (restart progress, ask the root to
///   re-present onboarding): with the funnel being the onboarding flow,
///   "start a study" and "walk the funnel from the picker" are the same act.
///   WP8's rewrite re-points this if its entry differs.
/// - `replayDemo` presents the in-app demo mirror (0082 screen 1c) outside
///   the funnel. Nil until WP8's demo mode exposes an entry; the browse
///   home hides its door while nil rather than showing a dead control.
@MainActor
enum HomeFunnelHooks {
    static var startStudy: () -> Void = {
        #if os(iOS)
        OnboardingProgress.shared.restart()
        OnboardingPresenter.shared.present()
        #endif
    }

    static var replayDemo: (() -> Void)?
}
