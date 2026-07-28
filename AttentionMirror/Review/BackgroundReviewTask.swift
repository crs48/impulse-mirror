import Foundation
#if os(iOS)
import BackgroundTasks
#endif

/// The weekly pre-warm (0050). iOS has no cron; this is one of several
/// opportunistic wake sources racing to satisfy the same latched work, and its
/// only job is to have the review **already written** by the time the banner
/// lands.
///
/// If iOS never runs it, nothing breaks: `WeeklyReviewCoordinator`'s
/// Sunday-19:00 backstop still fires and generation still happens on the tap or
/// the next foreground, exactly as it did before this file existed. That is why
/// adopting `BGTaskScheduler` here does not reopen 0038's "iOS never ran my
/// task" objection — the failure mode *is* the already-shipped behaviour.
///
/// macOS has no `BGTaskScheduler` (the Mac target compiles this whole
/// directory), so every entry point below is a no-op off iOS. The Mac app keeps
/// generate-on-foreground.
enum BackgroundReviewTask {
    /// Two identifiers, one handler body. `processing` buys minutes for a model
    /// call; `refresh` is a cheap ~30s second chance. Both must appear in
    /// `BGTaskSchedulerPermittedIdentifiers` (see project.yml) or `submit`
    /// throws `notPermitted`.
    static let processingId = "com.attentionmirror.review.weekly.processing"
    static let refreshId = "com.attentionmirror.review.weekly.refresh"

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

    /// Arm for the next Sunday close. Safe to call on every foreground:
    /// submitting an identifier that is already pending replaces it, so the
    /// requests cannot stack.
    static func arm(now: Date = Date()) {
        #if os(iOS)
        guard let next = WeeklyReviewCoordinator.nextClose(now: now) else { return }

        let processing = BGProcessingTaskRequest(identifier: processingId)
        processing.earliestBeginDate = next
        processing.requiresNetworkConnectivity = true
        // Deliberately false: most people are not charging on a Sunday evening,
        // and the work is one HTTP request plus a JSON write, not on-device
        // training. A longer window isn't worth excluding half the users.
        processing.requiresExternalPower = false

        let refresh = BGAppRefreshTaskRequest(identifier: refreshId)
        refresh.earliestBeginDate = next

        for request in [processing as BGTaskRequest, refresh as BGTaskRequest] {
            // Throws on the Simulator, and when the user has Background App
            // Refresh switched off. Both are fine: the backstop covers us.
            try? BGTaskScheduler.shared.submit(request)
        }
        #endif
    }

    /// The handler body, factored out of the `BGTask` plumbing so it runs
    /// without the framework — from a unit test, or the
    /// `-previewWeeklyBackground` launch argument. Generate, announce, re-arm.
    @MainActor
    @discardableResult
    static func run(now: Date = Date()) async -> StoredReview? {
        // 0053 — the resolver, like every other wake source. This is in fact the
        // wake source the model writer was designed for: `processing` buys
        // minutes, which is what a network generation wants, and the review is
        // then already on disk when the banner lands. Provision first — a cached
        // key makes this a no-op, and without one there is no model writer.
        await ReviewWriterResolver.ensureProvisioned()
        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: AppDatabase.shared.context, now: now,
            writer: ReviewWriterResolver.current())
        await WeeklyReviewCoordinator.announce(stored, now: now)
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
