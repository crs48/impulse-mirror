import Foundation
#if os(iOS)
import BackgroundTasks
#endif

/// The weekly pre-warm (0050, denotified by 0054). iOS has no cron; this is one
/// of several opportunistic wake sources racing to satisfy the same latched
/// work, and its only job is to have the review **already written** by the time
/// the user next opens the app (the home row's unviewed dot is the announcement).
///
/// If iOS never runs it, nothing breaks: generation still happens on the next
/// foreground, exactly as before this file existed. That is why adopting
/// `BGTaskScheduler` here does not reopen 0038's "iOS never ran my task"
/// objection — the failure mode *is* the already-shipped behaviour.
///
/// macOS has no `BGTaskScheduler` (the Mac target compiles this whole
/// directory), so every entry point below is a no-op off iOS. The Mac app keeps
/// generate-on-foreground.
enum BackgroundReviewTask {
    /// Two identifiers, one handler body. `processing` buys minutes for a model
    /// call; `refresh` is a cheap ~30s second chance. Both must appear in
    /// `BGTaskSchedulerPermittedIdentifiers` (see project.yml) or `submit`
    /// throws `notPermitted`.
    static let processingId = "app.attentionmirror.review.weekly.processing"
    static let refreshId = "app.attentionmirror.review.weekly.refresh"

    /// Register the launch handlers. **Must** run before the app finishes
    /// launching — so from `AttentionMirrorApp.init()`, not a `.task`.
    static func register() {
        #if os(iOS)
        for id in [processingId, refreshId] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
                handle(task)
            }
        }
        #endif
    }

    /// Arm for the next close, whatever the cadence says that is
    /// (`ReviewSchedule.active` — twice daily while the pipeline is under test,
    /// Sunday evening when it ships). Safe to call on every foreground:
    /// submitting an identifier that is already pending replaces it, so the
    /// requests cannot stack.
    ///
    /// A tighter cadence does not make iOS run us more often — `earliestBegin`
    /// is a floor, never a promise — which is exactly why the foreground path
    /// remains the guarantee and this remains an optimisation.
    static func arm(now: Date = Date()) {
        #if os(iOS)
        guard let next = WeeklyReviewCoordinator.nextClose(now: now) else { return }

        let processing = BGProcessingTaskRequest(identifier: processingId)
        processing.earliestBeginDate = next
        processing.requiresNetworkConnectivity = true
        // Deliberately false: most people are not charging at a given close,
        // and the work is one HTTP request plus a JSON write, not on-device
        // training. A longer window isn't worth excluding half the users.
        processing.requiresExternalPower = false

        let refresh = BGAppRefreshTaskRequest(identifier: refreshId)
        refresh.earliestBeginDate = next

        for request in [processing as BGTaskRequest, refresh as BGTaskRequest] {
            // Throws on the Simulator, and when the user has Background App
            // Refresh switched off. Both are fine: generation still happens on
            // the next foreground.
            try? BGTaskScheduler.shared.submit(request)
        }
        #endif
    }

    /// The handler body, factored out of the `BGTask` plumbing so it runs
    /// without the framework — from a unit test, or the
    /// `-previewWeeklyBackground` launch argument. Generate, re-arm.
    @MainActor
    @discardableResult
    static func run(now: Date = Date()) async -> StoredReview? {
        // 0053 — the resolver, like every other wake source. This is in fact the
        // wake source the model writer was designed for: `processing` buys
        // minutes, which is what a network generation wants, and the review is
        // then already on disk when the notification lands.
        //
        // 0056 — renew first, and a fresh key makes this a no-op with no
        // request. A renewal that fails while the current key is still inside
        // its three-day overlap is swallowed; one that fails with nothing usable
        // left throws, and the generation below then records an honest failure
        // rather than writing a template week.
        try? await ReviewWriterResolver.ensureProvisioned()
        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: AppDatabase.shared.context, now: now,
            writer: ReviewWriterResolver.current(now: now),
            source: .background)
        // 0063 — the finish ping, after the work rather than before it. A wake
        // that runs out of runtime should have spent it on the review; the
        // receipt stays owed and rides the next wake, which is the whole point
        // of it being an outbox rather than a call.
        await ReviewReceiptOutbox.flushOwed()
        arm(now: now)
        return stored
    }

    #if os(iOS)
    private static func handle(_ task: BGTask) {
        let work = Task { @MainActor in
            let stored = await run()
            task.setTaskCompleted(success: stored != nil)
        }
        // iOS reclaims the process when the budget runs out. Cancelling leaves
        // the week unlatched, so the next wake source picks it up.
        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }
    #endif
}
