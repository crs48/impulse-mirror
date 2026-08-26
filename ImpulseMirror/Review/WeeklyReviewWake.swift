import Foundation
import SwiftData

/// The one wake sequence, in one place, behind the Pro beta gate (0075) —
/// study-only since the 0080 swap.
///
/// Every wake source (foreground, the two background tasks, the Settings
/// debug row) calls through here, so "locked devices do not run the pipeline"
/// stays one `guard`, not three. What a wake does now:
///
/// 1. **The study path** (`StudyReviewFlow.run`, 0083 WP5): close the study
///    window if day 7 passed, and when the closing flow is complete, make the
///    one desk call, render, and archive the report. This is the ONLY
///    generation in the app.
/// 2. **Announce** a report this very wake produced ("your report is ready"),
///    through the same provisional-notification rules the weekly review
///    established (0056) — never for a retry, because a retry returns nil.
/// 3. **Flush the receipt outbox** (0063). Receipts now carry study outcomes
///    only, which also retires the Wave-2 retro's receipt-key collision: the
///    weekly path keyed receipts by its close day and the study path keys
///    them by the study's closing day, and with both alive one `owe` could
///    replace the other's row. Only one writer remains.
/// 4. **Re-arm** the background pre-warm — for the active study's end date,
///    not a weekly close. No study, no arming: there is nothing to wake for.
///
/// What is GONE from this sequence, deliberately (0080): the desk-key
/// renewal (`ReviewWriterResolver.ensureProvisioned` — the study path rides
/// per-study credits from `StudyCreditVault`, so wakes no longer touch the
/// weekly key route) and the weekly generation
/// (`WeeklyReviewCoordinator.generateIfDue`). A week of old-style reach data
/// produces no desk call and no card JSON; `StudyWakeTests` pins that.
///
/// A locked device still neither calls the desk nor records anything: the
/// study step, the announcement, and the receipt flush all sit behind the
/// gate. The re-arm still happens (harmless: it only schedules, and with no
/// study it schedules nothing), so the background schedule is live the moment
/// the gate opens.
enum WeeklyReviewWake {
    /// The collaborators are injectable so the locked and unlocked halves can
    /// each be asserted without a singleton in the way. Nil means the shipping
    /// singletons and the vaulted credit; tests hand in temp stores, a
    /// repo-rooted pack library, a canned credit, and a spy notification
    /// center.
    @MainActor
    @discardableResult
    static func run(ctx: ModelContext,
                    now: Date = Date(),
                    source: ReviewRun.Source,
                    gate: ProBeta = .shared,
                    session: URLSession = .shared,
                    defaults: UserDefaults = .standard,
                    announce: Bool = true,
                    announcer: NotificationScheduling = SystemNotificationCenter(),
                    studyReports: StudyReportStore? = nil,
                    studyProposals: StudyProposalsStore? = nil,
                    packs: StudyPackLibrary? = StudyPackLibrary.bundled,
                    studyCredit: ((Study) -> String?)? = nil) async -> StoredStudyReport? {
        guard gate.isActive else {
            // A locked device has no study, so this arms nothing — but going
            // through the same call keeps the property visible in one place.
            BackgroundReviewTask.arm(now: now, at: nextStudyWake(ctx: ctx, now: now))
            return nil
        }
        // 0083 WP5, resequenced by Wave 3.5 — the study path is the whole
        // pipeline now (WP7-swap retired weekly generation): close the window
        // if day 7 passed; at closingDue make the one desk call and persist
        // the proposals the closing UI sorts and picks from (phase A,
        // idempotent); once the closing flow is complete, render from the
        // week plus the persisted proposals and archive the report (phase B,
        // no desk call).
        let stored = await StudyReviewFlow.run(ctx: ctx, now: now, session: session,
                                               reports: studyReports ?? .shared,
                                               proposals: studyProposals ?? .shared,
                                               packs: packs,
                                               credit: studyCredit ?? { StudyCreditVault.credit(for: $0) },
                                               defaults: defaults)
        // Only a report produced by THIS wake announces: a nil covers both
        // "nothing due" and "retry later", and re-announcing an already-stored
        // report on every foreground would be a nag, not news.
        if announce, let stored {
            await ReviewAnnounce.announce(stored, center: announcer)
        }
        // 0063 — the finish ping, after the work rather than before it. If a
        // wake runs out of runtime the receipt stays owed and rides the next
        // one, which is the whole point of it being an outbox.
        await ReviewReceiptOutbox.flushOwed(defaults: defaults, session: session)
        BackgroundReviewTask.arm(now: now, at: nextStudyWake(ctx: ctx, now: now))
        return stored
    }

    /// When the background pre-warm should next fire: the active study's end
    /// instant, so the window closes (and, once the closing flow is done, the
    /// report generates) even on a phone left in a drawer. Nil — no active
    /// study, or its end already passed (the wake that is running handles it)
    /// — means nothing to arm for.
    @MainActor
    static func nextStudyWake(ctx: ModelContext, now: Date = Date()) -> Date? {
        guard let endsAt = StudyStore(context: ctx).activeStudy?.endsAt,
              endsAt > now else { return nil }
        return endsAt
    }
}
