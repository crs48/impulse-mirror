import Foundation
import SwiftData
import Observation

/// What remains of the weekly close-out after the 0080 swap: the close
/// **identity** clock, and nothing that generates.
///
/// The card-deck weekly review is retired. The generation half of this file —
/// `generate`, `generateIfDue`, `generateWeek`, the deadline, the in-flight
/// set, the research-contribution hook — is deleted, and `WeeklyReviewWake`
/// runs the study path only (`StudyReviewFlow`). No wake source arms for a
/// weekly close, calls the desk for one, or writes a card JSON.
///
/// What survives, and why each piece is still load-bearing:
///
/// - **The close clock** (`lastClose` / `owedCloses` / `nextClose` /
///   `closeKey` / `label`, over `ReviewSchedule`): stored card-era reviews
///   are named by close keys, `ReviewStore`'s pre-0054 purge unlatches by
///   them, and `WeeklyReviewStatus` (the Diagnostics sentence, WP9/WP10's to
///   remove) still describes the last close. The identity rules — the hour
///   rides in the key only under a multi-close cadence — are unchanged, so
///   no stored week is orphaned.
/// - **The latch plumbing** (`considered` / `unlatch` / `retry` over
///   `ReviewOutbox`): reads and clears state; nothing writes new records.
/// - **`backfillCloses`**: sizes `owedCloses` and bounds `ReviewOutbox`'s
///   ledger, exactly as before.
///
/// The DEBUG-only shims at the bottom exist for one reason: `App/` and
/// `Settings/` are WP9's surface (being re-rooted in parallel, untouchable
/// from this PR) and their debug affordances still name these symbols. They
/// generate nothing. Delete them with WP9's integration.
enum WeeklyReviewCoordinator {
    /// How far back a returning user's missed closes were written, and still
    /// the bound on `ReviewOutbox`'s ledger. Counted in **closes**, not weeks.
    static let backfillCloses = 4

    /// The most recent close at or before `now`, or nil if the calendar is being
    /// unreasonable.
    static func lastClose(now: Date = Date(),
                          calendar: Calendar = .current,
                          schedule: ReviewSchedule = .active) -> Date? {
        closesThrough(now, calendar: calendar, schedule: schedule,
                      daysBack: schedule.daysBetweenCloseDays + 1).last
    }

    /// The closes inside the backfill window, **oldest first** — the most
    /// recent one plus the `count - 1` before it.
    static func owedCloses(now: Date = Date(),
                           count: Int = backfillCloses,
                           calendar: Calendar = .current,
                           schedule: ReviewSchedule = .active) -> [Date] {
        let wanted = max(1, count)
        // Enough days to contain `wanted` closes at this cadence, plus a day of
        // slack for the one that may already have passed today. Over-reaching is
        // free — the suffix trims — and under-reaching silently shortens the
        // window, so the arithmetic errs upward.
        let daysBack = (wanted / schedule.closesPerDay + 1) * schedule.daysBetweenCloseDays + 1
        return Array(closesThrough(now, calendar: calendar, schedule: schedule,
                                   daysBack: daysBack).suffix(wanted))
    }

    /// The next close strictly after `now`. Nothing arms on this any more
    /// (the background pre-warm keys on the active study's end date since the
    /// 0080 swap); it stays because the schedule tests pin the calendar math
    /// and the identity rules through it.
    static func nextClose(now: Date = Date(),
                          calendar: Calendar = .current,
                          schedule: ReviewSchedule = .active) -> Date? {
        (0...(schedule.daysBetweenCloseDays + 1))
            .compactMap { calendar.date(byAdding: .day, value: $0, to: now) }
            .flatMap { schedule.closes(on: $0, calendar: calendar) }
            .first { $0 > now }
    }

    /// Every close at or before `now` within the last `daysBack` days, ascending.
    /// The one place the day-walk lives, so `lastClose` and `owedCloses` cannot
    /// disagree about what counts as a close.
    private static func closesThrough(_ now: Date,
                                      calendar: Calendar,
                                      schedule: ReviewSchedule,
                                      daysBack: Int) -> [Date] {
        (0...max(0, daysBack)).reversed()
            .compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }
            .flatMap { schedule.closes(on: $0, calendar: calendar) }
            .filter { $0 <= now }
    }

    /// The identity of one close: the name of its stored-review file, its
    /// outbox key, its run-log key.
    ///
    /// **Carries the hour when the cadence closes more than once a day.** One
    /// close a day — the weekly cadence — keeps the plain `yyyy-MM-dd` key it
    /// has always had, so no stored review is ever orphaned by a cadence
    /// change. Lexicographic order is chronological order either way, which
    /// `ReviewStore.headlineBefore` and the store's own sort both depend on;
    /// the zero-padded hour is what keeps that true.
    static func closeKey(_ date: Date, schedule: ReviewSchedule = .active) -> String {
        let df = DateFormatter()
        df.dateFormat = schedule.closesPerDay > 1 ? "yyyy-MM-dd-HH" : "yyyy-MM-dd"
        return df.string(from: date)
    }

    /// A close identity rendered for a person: `2026-08-01-08` → `2026-08-01
    /// 08:00`. A day-resolution key is already readable and comes back
    /// unchanged.
    static func label(forKey key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 4 else { return key }
        return "\(parts[0])-\(parts[1])-\(parts[2]) \(parts[3]):00"
    }

    // MARK: - The latch plumbing

    /// Has this week already been settled — written, correctly found to have
    /// nothing to say, or abandoned? (Historical state only: nothing settles
    /// new weeks since the swap.)
    @MainActor
    static func considered(_ weekEnding: String,
                           _ outbox: ReviewOutbox = .shared) -> Bool {
        outbox.isSettled(weekEnding)
    }

    /// Forget one week's latch — used when its stored review is purged as a
    /// pre-0054 artifact (`ReviewStore.load`). With generation retired the
    /// unlatch no longer triggers a rewrite; it keeps the ledger from
    /// claiming a week whose file is gone.
    @MainActor
    static func unlatch(_ weekEnding: String, _ outbox: ReviewOutbox = .shared) {
        outbox.forget(weekEnding)
    }

    /// Re-open a failed week, clearing its backoff — the "Try again" button on
    /// the Diagnostics status row (WP9/WP10 retire the row; until then the tap
    /// must keep doing what its copy says it does to the ledger, even though
    /// no generation will follow).
    @MainActor
    static func retry(_ weekEnding: String, outbox: ReviewOutbox = .shared) {
        outbox.retryNow(weekEnding)
        ProviderBreaker.reset()
    }

    // MARK: - WP9 compile shims (DEBUG only — delete with WP9's integration)

    #if DEBUG
    /// **Shim.** The weekly card review is retired (0080 swap): nothing
    /// generates one, and this returns nil unconditionally. It keeps its name
    /// and shape because `App/ImpulseMirrorApp.swift`'s debug affordances
    /// (`-previewWeeklyBackground`, `-previewProvisionedReview`,
    /// `-previewEntitledReview`) still call it, and `App/` is WP9's surface —
    /// being re-rooted in parallel, untouchable from this PR. The affordances
    /// die with WP9's re-root; this shim dies with them.
    @MainActor
    @discardableResult
    static func generateIfDue(ctx: ModelContext,
                              now: Date = Date(),
                              writer: ReviewWriter?,
                              source: ReviewRun.Source = .foreground) async -> StoredReview? {
        Log.review.notice("generateIfDue: the weekly card review is retired (0080); nothing generated")
        return nil
    }

    /// Forget every settled week (the `-previewWeeklyBackground` affordance's
    /// reset). Regenerates nothing since the swap.
    @MainActor
    static func forgetConsideredWeek(outbox: ReviewOutbox = .shared) {
        for week in outbox.records.keys { outbox.forget(week) }
    }

    /// Forget the settled state **and** discard the stored review. Regenerates
    /// nothing since the swap; still useful for clearing a card-era week from
    /// a dev device.
    @MainActor
    static func forgetClosedWeek(now: Date = Date(),
                                 store: ReviewStore = .shared,
                                 outbox: ReviewOutbox = .shared) {
        forgetConsideredWeek(outbox: outbox)
        ProviderBreaker.reset()
        guard let close = lastClose(now: now) else { return }
        store.forget(closeKey(close))
    }
    #endif
}

/// **Vestigial** (0080 swap): the wrapped cover this routed into is deleted,
/// so presenting through here shows nothing. It compiles because the old home
/// (`TargetsListView`, WP9 deletes it) still holds one as state and `App/`'s
/// debug affordances still call it. The study report's counterpart is
/// `StudyReportRouter`. Delete with WP9's integration.
@MainActor
@Observable
final class WrappedReviewRouter {
    static let shared = WrappedReviewRouter()
    init() {}

    var presented: StoredReview?
    /// Debug affordance: which card the cover opened on (nil = the hero).
    var startCard: CardKind?

    func present(_ review: StoredReview, startAt: CardKind? = nil) {
        startCard = startAt
        presented = review
    }

    func presentLatest() {
        if let latest = ReviewStore.shared.latest { present(latest) }
    }

    func dismiss() { presented = nil }
}
