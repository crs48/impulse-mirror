import Foundation
import SwiftData

/// Whether first-run onboarding presents, and nothing else (0072).
///
/// Every caller asks this type; nothing outside it reads the completion flag,
/// so the policy is one function to argue with rather than a condition copied
/// to three call sites.
///
/// Four signals, in priority order:
///   1. The debug overrides — the branch switch below, and the launch argument.
///   2. **Is onboarding already in progress?** If so it resumes, whatever else
///      is true. This has to outrank signal 3, and the reason is not obvious:
///      the picker creates a `Target` *in the middle of the flow*, so from the
///      moment someone chooses their first app "this device has Mirrors" is
///      true while onboarding is still running. Without this, anyone
///      interrupted between picking an app and finishing its automation was
///      dropped on the home screen with a Mirror that never fires and no way
///      back to the walk that would have fixed it.
///   3. Does this device already have Mirrors? A person with Mirrors must never
///      be asked to create their first one, whatever the flag says. A flag can
///      be lost (reinstall, a write that did not survive a crash); a store full
///      of targets cannot.
///   4. The persisted completion flag, which is what records "reached the end"
///      — a state signal 3 cannot represent on its own.
///
/// **The flag is deliberately per-device.** CLAUDE.md's sync rules ask that a
/// new latch justify itself rather than quietly becoming an N-devices-N-rows
/// bug at sync-enablement time. This one justifies itself: iOS personal
/// automations do not sync between devices, so a second iPhone genuinely does
/// need its own setup walk. Do not "fix" it into a synced value.
///
/// **Signal 2 expires at sync.** `Target` rows sync under 0065, so a second
/// device would inherit Mirrors it has no automations for and skip the one
/// screen that would have told it to make them. When sync lands, swap
/// `hasMirrors` for a check on `AutomationVerification` — "has any automation
/// ever fired on THIS device" is device-local by construction, and is the
/// honest reading of "this device is set up". That is the only line that
/// changes.
@MainActor
enum OnboardingGate {

    /// Present onboarding on every launch. **Off, and it ships off** — it
    /// exists so the flow could be iterated on without wiping the app between
    /// runs, and `OnboardingGateTests.testForceEveryLaunchIsOffBeforeMerge`
    /// now fails rather than skips if it is ever turned back on and left on.
    ///
    /// Turn it on locally while working on the carousel; put it back before you
    /// commit. On means every user is re-onboarded on every cold start forever,
    /// which is why the test guards it rather than trusting the comment.
    ///
    /// For a one-off replay there is no need to touch this at all: Settings →
    /// Developer → Replay Onboarding restarts the flow immediately, in a build
    /// that behaves like a real one the rest of the time.
    static let forceEveryLaunch = false

    /// The DEBUG launch argument, for headless runs and snapshot tests. Unlike
    /// the constant above, this one survives the merge: `-previewOnboarding`
    /// joins the ~20 other `-previewX` affordances the app root already
    /// documents.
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
        if hasMirrors(ctx: ctx) { return false }
        return !OnboardingProgress.shared.completed
    }

    /// Either debug override is on.
    static var isForced: Bool { forceEveryLaunch || forcedByLaunchArgument }

    /// Someone is part-way through: they have left the carousel but not
    /// finished. `step` alone is not enough — a completed run leaves `step` at
    /// `.setup` forever — so this is explicitly "started and not finished".
    static var isInProgress: Bool {
        let progress = OnboardingProgress.shared
        return !progress.completed && progress.step != .carousel
    }

    /// Completion by deed (0078 review): "Open Shortcuts" no longer finishes
    /// the flow — the guide has to survive the round trip — so a user who
    /// built the automation out in Shortcuts and never came back to tap
    /// "Done" would re-enter the setup step on every launch, forever, over a
    /// working mirror. A recorded firing for the setup target IS the
    /// completion; stamp it at launch, before `shouldPresent` reads.
    ///
    /// A separate writer, like `rewindIfForced` below and for the same
    /// reason: `shouldPresent` is a query, and a query that quietly mutates
    /// the thing it reports on is a trap.
    static func completeIfSetupFinished() {
        let progress = OnboardingProgress.shared
        guard !progress.completed, progress.step == .setup,
              let id = progress.setupTargetId,
              AutomationVerification.hasFired(targetId: id) else { return }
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
    /// on:** the resume-after-Shortcuts path cannot be exercised by cold
    /// launch, because every cold launch rewinds. Test that with the override
    /// off, or from Settings → Developer → Replay Onboarding.
    ///
    /// `forced` is injectable for the reason it is on `shouldPresent`, and the
    /// reason is sharper here: both of this function's tests used to be skipped
    /// unless the ambient override happened to match what they were checking,
    /// so exactly one of the two ever ran, and *neither* ran once the switch
    /// went off. A behaviour whose tests disappear when a constant changes is
    /// not tested.
    static func rewindIfForced(forced: Bool? = nil) {
        guard forced ?? isForced else { return }
        OnboardingProgress.shared.restart()
    }

    /// Any target at all, tracked or not: an untracked target is still someone
    /// who has been here before, and untracking is soft (0016) precisely so
    /// that history survives it.
    ///
    /// `fetchCount` with a limit rather than `fetch`: this runs on the launch
    /// path before the first frame, and it needs a yes/no, not 220 rows.
    static func hasMirrors(ctx: ModelContext) -> Bool {
        var d = FetchDescriptor<Target>()
        d.fetchLimit = 1
        return ((try? ctx.fetchCount(d)) ?? 0) > 0
    }
}
