import Foundation
#if os(iOS)
import BackgroundTasks
#endif

/// The background pre-warm (0050, denotified by 0054, re-pointed at studies by
/// the 0080 swap). iOS has no cron; this is one of several opportunistic wake
/// sources racing to satisfy the same latched work, and its only job now is to
/// have the study's window **already closed** — and, once the closing flow is
/// done, the report already written — by the time the user next opens the app.
///
/// It arms for the active study's end date rather than a weekly close: the
/// weekly cadence retired with the card review, and a device with no study has
/// nothing to wake for, so it submits nothing at all.
///
/// If iOS never runs it, nothing breaks: the window still closes on the next
/// foreground, exactly as before this file existed. That is why adopting
/// `BGTaskScheduler` here does not reopen 0038's "iOS never ran my task"
/// objection — the failure mode *is* the already-shipped behaviour.
///
/// macOS has no `BGTaskScheduler` (the Mac target compiles this whole
/// directory), so every entry point below is a no-op off iOS. The Mac app keeps
/// wake-on-foreground.
enum BackgroundReviewTask {
    /// Two identifiers, one handler body. `processing` buys minutes for the
    /// desk call; `refresh` is a cheap ~30s second chance. Both must appear in
    /// `BGTaskSchedulerPermittedIdentifiers` (see project.yml) or `submit`
    /// throws `notPermitted`. The identifiers keep their historical names on
    /// purpose: they are wired into the Info.plist and pending requests on
    /// installed devices, and renaming them buys nothing.
    static let processingId = "com.impulsemirror.review.weekly.processing"
    static let refreshId = "com.impulsemirror.review.weekly.refresh"

    /// Register the launch handlers. **Must** run before the app finishes
    /// launching — so from `ImpulseMirrorApp.init()`, not a `.task`.
    static func register() {
        #if os(iOS)
        for id in [processingId, refreshId] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
                handle(task)
            }
        }
        #endif
    }

    /// Arm for `wakeDate` — the active study's end instant, computed by
    /// `WeeklyReviewWake.nextStudyWake`. Nil (no study, or its end already
    /// passed) submits nothing. Safe to call on every foreground: submitting
    /// an identifier that is already pending replaces it, so the requests
    /// cannot stack — and arming with nil deliberately leaves any pending
    /// request alone rather than cancelling it (a no-op is always safe; a
    /// cancel would need to be right).
    ///
    /// `earliestBegin` is a floor, never a promise — which is exactly why the
    /// foreground path remains the guarantee and this remains an optimisation.
    static func arm(now: Date = Date(), at wakeDate: Date?) {
        #if os(iOS)
        guard let next = wakeDate, next > now else { return }

        let processing = BGProcessingTaskRequest(identifier: processingId)
        processing.earliestBeginDate = next
        processing.requiresNetworkConnectivity = true
        // Deliberately false: most people are not charging when their week
        // ends, and the work is one HTTP request plus a JSON write, not
        // on-device training. A longer window isn't worth excluding half the
        // users.
        processing.requiresExternalPower = false

        let refresh = BGAppRefreshTaskRequest(identifier: refreshId)
        refresh.earliestBeginDate = next

        for request in [processing as BGTaskRequest, refresh as BGTaskRequest] {
            // Throws on the Simulator, and when the user has Background App
            // Refresh switched off. Both are fine: the window still closes on
            // the next foreground.
            try? BGTaskScheduler.shared.submit(request)
        }
        #endif
    }

    /// The handler body, factored out of the `BGTask` plumbing so it runs
    /// without the framework — from a unit test, or a launch argument.
    /// Runs the one wake sequence; the wake re-arms internally.
    @MainActor
    @discardableResult
    static func run(now: Date = Date()) async -> StoredStudyReport? {
        // 0075 — the shared sequence, gate included. This is in fact the wake
        // source the desk call was designed for: `processing` buys minutes,
        // which is what a network generation wants, and the report is then
        // already on disk when the notification lands.
        await WeeklyReviewWake.run(ctx: AppDatabase.shared.context,
                                   now: now, source: .background)
    }

    #if os(iOS)
    private static func handle(_ task: BGTask) {
        let work = Task { @MainActor in
            let stored = await run()
            task.setTaskCompleted(success: stored != nil)
        }
        // iOS reclaims the process when the budget runs out. Cancelling leaves
        // the report unwritten and the study unsettled, so the next wake
        // source picks it up.
        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }
    #endif
}
