import Foundation
import SwiftData

/// Whether the onboarding funnel presents, and nothing else (0072, re-keyed
/// on studies by 0082/0083 WP8).
///
/// Every caller asks this type; nothing outside it reads the completion flag,
/// so the policy is one function to argue with rather than a condition copied
/// to three call sites.
///
/// Four signals, in priority order:
///   1. The debug overrides — the branch switch below, and the launch argument.
///   2. **Is the funnel already in progress?** If so it resumes, whatever else
///      is true. This has to outrank signal 3, and the reason is not obvious:
///      the purchase step mints a `Study` row *in the middle of the flow*, so
///      from the moment someone pays, "this device has a study" is true while
///      onboarding is still running. Without this, anyone interrupted between
///      paying and finishing the automation walk was dropped on the home
///      screen with a paid week that never begins and no way back to the walk
///      that would have started it. (0072's version of this trap was the
///      picker's `Target`; the funnel no longer creates one before purchase,
///      but the shape of the trap is identical.)
///   3. Does this device already have a study — active or past? A person with
///      any study row must never be walked through "pick your first app"
///      again, whatever the flag says. A flag can be lost (reinstall, a write
///      that did not survive a crash); a store with a study row cannot.
///      Deliberately NOT "has Mirrors" any more: v2 is study-only (0082), so
///      a v1 device with targets but no studies is exactly the device the new
///      funnel exists for.
///   4. The persisted completion flag, which is what records "reached the
///      end" — including the paywall's "Not yet" decline, a state signal 3
///      cannot represent because declining mints nothing.
///
/// **The flag is deliberately per-device.** CLAUDE.md's sync rules ask that a
/// new latch justify itself rather than quietly becoming an N-devices-N-rows
/// bug at sync-enablement time. This one justifies itself: iOS personal
/// automations do not sync between devices, so a second iPhone genuinely does
/// need its own setup walk. Do not "fix" it into a synced value.
///
/// **Signal 3 expires at sync**, same as its 0072 predecessor: `Study` rows
/// would sync under 0065, so a second device would inherit a study it has no
/// automation for. When sync lands, the device-local check is
/// `AutomationVerification` — "has any automation ever fired on THIS device".
@MainActor
enum OnboardingGate {

    /// Present onboarding on every launch. **Off, and it ships off** — it
    /// exists so the flow could be iterated on without wiping the app between
    /// runs, and `OnboardingGateTests.testForceEveryLaunchIsOff` fails rather
    /// than skips if it is ever turned back on and left on.
    ///
    /// Turn it on locally while working on the funnel; put it back before you
    /// commit. For a one-off replay there is no need to touch this at all:
    /// Settings → Developer → Replay Onboarding restarts the flow immediately.
    static let forceEveryLaunch = false

    /// The DEBUG launch argument, for headless runs and snapshot tests.
    static var forcedByLaunchArgument: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewOnboarding")
        #else
        false
        #endif
    }

    /// `forced` is an injectable override rather than a direct read of the two
    /// constants, so the *policy* stays testable while an override is on.
    /// Without it, every assertion below signal 1 would be skipped on the branch
    /// where `forceEveryLaunch` is true — which is precisely the branch where
    /// the policy is being written, and the one place those tests earn their
    /// keep.
    ///
    /// Optional-with-nil rather than a defaulted expression: a default argument
    /// is evaluated in a nonisolated context, and both overrides are
    /// `@MainActor`. Resolving inside the body is the whole fix.
    static func shouldPresent(ctx: ModelContext, forced: Bool? = nil) -> Bool {
        if forced ?? isForced { return true }
        if isInProgress { return true }
        if hasStudies(ctx: ctx) { return false }
        return !OnboardingProgress.shared.completed
    }

    /// Either debug override is on.
    static var isForced: Bool { forceEveryLaunch || forcedByLaunchArgument }

    /// Someone is part-way through: they have left the carousel but not
    /// finished. `step` alone is not enough — a completed run leaves `step` at
    /// its last value forever — so this is explicitly "started and not
    /// finished".
    static var isInProgress: Bool {
        let progress = OnboardingProgress.shared
        return !progress.completed && progress.step != .carousel
    }

    /// Completion by deed (0084 review, widened by WP8): a recorded firing
    /// for the setup target IS step 5 succeeding — the user may have built
    /// the automation out in Shortcuts and never come back to tap "Done".
    /// Stamp it at launch, before `shouldPresent` reads.
    ///
    /// In the funnel this firing is also the study's starting gun (0082:
    /// day 0 begins at verification, and no state may exist in which a paid
    /// week waits on a tap) — so the purchased study is moved
    /// `purchased → configured → active` here too, through the one funnel
    /// API on `StudyStore`. The seam records the same transition the moment
    /// the automation actually fires (`ReflectBeforeOpeningIntent`), so this
    /// is the belt to that suspender: whichever runs first wins, and both are
    /// idempotent.
    ///
    /// A separate writer, like `rewindIfForced` below and for the same
    /// reason: `shouldPresent` is a query, and a query that quietly mutates
    /// the thing it reports on is a trap.
    ///
    /// `store` is optional-with-nil for the same nonisolated-default reason
    /// as `forced` on `shouldPresent`.
    static func completeIfSetupFinished(store: StudyStore? = nil) {
        let progress = OnboardingProgress.shared
        guard !progress.completed, progress.step == .setup,
              let id = progress.setupTargetId,
              AutomationVerification.hasFired(targetId: id) else { return }
        (store ?? StudyStore.shared).beginStudyForVerifiedAutomation(targetId: id)
        progress.completed = true
    }

    /// Rewind, if a debug override is what is presenting onboarding.
    ///
    /// Called by the app root at launch, and separate from `shouldPresent`
    /// because it writes: a query that quietly mutates the thing it reports on
    /// is the kind of function nobody trusts twice.
    ///
    /// The override means "always go through onboarding on every run", and
    /// without this it meant "always show onboarding, resuming wherever you
    /// last got to" — which pins the build to the last screen anyone reached
    /// and hides every screen before it. **Consequence while an override is
    /// on:** the resume paths cannot be exercised by cold launch, because
    /// every cold launch rewinds. Test those with the override off, or from
    /// Settings → Developer → Replay Onboarding.
    static func rewindIfForced(forced: Bool? = nil) {
        guard forced ?? isForced else { return }
        OnboardingProgress.shared.restart()
    }

    /// Any study at all, in any state: an archived study is still someone who
    /// has been here before, and a purchased-but-never-configured one is
    /// someone whose money must not be greeted with "pick your first app".
    ///
    /// `fetchCount` with a limit rather than `fetch`: this runs on the launch
    /// path before the first frame, and it needs a yes/no, not the rows.
    static func hasStudies(ctx: ModelContext) -> Bool {
        var d = FetchDescriptor<Study>()
        d.fetchLimit = 1
        return ((try? ctx.fetchCount(d)) ?? 0) > 0
    }
}
