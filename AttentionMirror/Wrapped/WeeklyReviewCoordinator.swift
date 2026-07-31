import Foundation
import SwiftData
import Observation

/// The weekly close-out (0045, rescheduled by 0050, denotified by 0054,
/// renotified and de-floored by 0056). A week closes Sunday at 18:00 local.
///
/// ## Wake-source redundancy — the property this file exists to preserve
///
/// Four independent triggers race to settle a closed week, and **any one of them
/// alone is sufficient**:
///
/// | Trigger | Fires when | Covers |
/// | --- | --- | --- |
/// | `BGProcessingTask` | device idle, post-close | the user who never opens the app on Sunday |
/// | `BGAppRefresh` | cheap ~30s window, post-close | the same, when processing is never scheduled |
/// | foreground `.task` / `scenePhase` | every launch and return to active | everybody, eventually |
/// | `owedCloses` backfill | any of the above | up to four missed weeks at once |
///
/// The background pre-warm is therefore a **latency optimisation, not the
/// guarantee**. Apple's own Screen Time weekly report cannot promise a
/// particular Sunday either; the target is *late is fine, missing is not*, and
/// the backfill is what makes the second half true. Any change here must be
/// checked against that property — `WakeSourceTests` asserts it directly.
///
/// ## No floor (0056)
///
/// The writer is the desk-provisioned model, or nothing. `TemplateWriter` is no
/// longer reachable from this path: as the past-deadline fallback it wrote a
/// polished review for a completely broken pipeline, which made success and
/// failure indistinguishable to the user and nearly so to us. A week nobody can
/// write is now recorded as `failed`, reported at error level, and said out loud
/// in the UI.
enum WeeklyReviewCoordinator {
    static let closeHour = 18       // Sunday 6pm: the week is over
    /// How long past the close we keep retrying before declaring the week lost
    /// (0050, re-chosen by 0056).
    ///
    /// **48 hours — Tuesday 18:00 local — up from 15.** The old number was
    /// picked when the deadline meant "stop trying and write the template
    /// instead", so arriving at it early was cheap: the user still got a review.
    /// With no floor beneath it the deadline now means "give up", and the same
    /// fifteen hours would turn a Sunday-evening provider outage that clears on
    /// Monday afternoon into a permanently lost week.
    ///
    /// Not longer than this. The deadline is also when *we* find out — the
    /// abandonment is the only error-level event in the ledger — and a week's
    /// silence before an alert would defeat the point of raising it.
    static let deadlineHours = 48
    /// How far back a returning user's missed weeks are written. Bounded on
    /// purpose: coming back after a year should not mint fifty two reviews, and
    /// a month of silence is the realistic case worth covering.
    static let backfillWeeks = 4

    /// The most recent Sunday-18:00 at or before `now`, or nil if the
    /// calendar is being unreasonable.
    static func lastClose(now: Date = Date(),
                          calendar: Calendar = .current) -> Date? {
        for daysBack in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: -daysBack, to: now),
                  calendar.component(.weekday, from: day) == 1 else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = closeHour
            if let close = calendar.date(from: comps), close <= now { return close }
        }
        return nil
    }

    /// The closes that could still be owed a review, **oldest first** — the most
    /// recent one plus the `backfillWeeks - 1` before it.
    ///
    /// Oldest first matters: each week's `lastHeadline` reads the review of the
    /// week before it, so backfilling forwards gives a returning user the same
    /// continuity they would have had by opening the app every Sunday.
    static func owedCloses(now: Date = Date(),
                           weeks: Int = backfillWeeks,
                           calendar: Calendar = .current) -> [Date] {
        guard let latest = lastClose(now: now, calendar: calendar) else { return [] }
        return (0..<max(1, weeks))
            .compactMap { calendar.date(byAdding: .day, value: -7 * $0, to: latest) }
            .reversed()
    }

    /// The next Sunday-18:00 strictly after `now` — what the background
    /// requests arm for (0050).
    static func nextClose(now: Date = Date(),
                          calendar: Calendar = .current) -> Date? {
        for daysAhead in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: daysAhead, to: now),
                  calendar.component(.weekday, from: day) == 1 else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = closeHour
            if let close = calendar.date(from: comps), close > now { return close }
        }
        return nil
    }

    // MARK: - Generation

    /// What one generation run concluded.
    ///
    /// The distinction that matters is `silent` vs `retry` vs `failed`. A
    /// below-floor week is a **terminal correct answer** and settles quietly; a
    /// transport failure must leave the week open so the next wake source tries
    /// again (0050 — the pre-0050 code settled both and permanently lost a week
    /// to one offline moment); and past the deadline a week nobody could write
    /// is **failed**, which is loud (0056).
    ///
    /// `failed` replaced a fourth possibility: falling back to the offline
    /// template. That produced a polished review for a completely broken
    /// pipeline, so success and failure were byte-identical to the user and
    /// nearly so to us. A week we could not write is now a week we say we could
    /// not write.
    enum GenerationOutcome: Equatable {
        case produced(WeeklyReview, writer: String)
        case silent
        case retry(ReviewError)
        case failed(ReviewError)
    }

    /// The retry policy for an already-built digest. Free of SwiftData and the
    /// store singleton so every failure edge is unit testable.
    ///
    /// Assumes the caller has already checked the evidence floor — since 0056
    /// that check lives in `generateWeek`, because it used to live inside
    /// `TemplateWriter.write` and would have been deleted along with it.
    @MainActor
    static func generate(digest: WeeklyDigest,
                         close: Date,
                         now: Date,
                         writer: ReviewWriter?) async -> GenerationOutcome {
        guard let writer else {
            // No usable key. Retryable before the deadline — a renewal may yet
            // succeed on a later wake — and a lost week after it.
            return past(deadline: close, now: now) ? .failed(.missingKey) : .retry(.missingKey)
        }
        do {
            let review = try await writer.write(digest)
            ProviderBreaker.recordSuccess()
            return .produced(review, writer: writer.name)
        } catch ReviewError.belowEvidenceFloor {
            return .silent                      // the correct output (0038)
        } catch {
            let failure = (error as? ReviewError) ?? .malformedResponse
            ProviderBreaker.recordFailure(failure)

            // 0056 — the provider says this key is dead. Nothing else clears it,
            // and before this the install spent the rest of its life failing
            // with a corpse in the Keychain that `hasProvisionedKey` reported as
            // perfectly fine.
            if case .upstream(let status, _) = failure, status == 401 || status == 403 {
                ProvisionedKey.invalidate()
            }

            // Every attempt is recorded, not just the terminal one. `FailureLog`
            // already forwards to Sentry and `telemetryCode` is the content-free
            // projection built for exactly this (0052) — the only thing missing
            // was the call.
            FailureLog.shared.record(.reviewWriterThrew, detail: failure.telemetryCode)

            return past(deadline: close, now: now) ? .failed(failure) : .retry(failure)
        }
    }

    private static func past(deadline close: Date, now: Date) -> Bool {
        now >= close.addingTimeInterval(TimeInterval(deadlineHours * 3600))
    }

    /// Generate the closed week's review if it hasn't been produced yet.
    /// Returns the stored review when one was written. A below-floor week
    /// produces nothing, and that is the
    /// correct output (0038); the week latches so it isn't re-examined on every
    /// foreground. A *failed* week does not latch.
    @MainActor
    @discardableResult
    static func generateIfDue(ctx: ModelContext,
                              now: Date = Date(),
                              writer: ReviewWriter?,
                              store: ReviewStore = .shared,
                              defaults: UserDefaults = .standard,
                              consent: TelemetryConsent = .shared,
                              outbox: ReviewOutbox = .shared,
                              runLog: ReviewRunLog = .shared,
                              source: ReviewRun.Source = .foreground,
                              announce: Bool = true,
                              announcer: NotificationScheduling = SystemNotificationCenter()
) async -> StoredReview? {
        // Every close that could still be owed a review, oldest first (0055).
        // Before this, only the most recent close was ever examined, so a week
        // you did not open the app during was skipped permanently — the reaches
        // survived, but no review was ever written for them and nothing said so.
        var newest: StoredReview?
        for close in owedCloses(now: now) {
            if let stored = await generateWeek(close: close, ctx: ctx, now: now,
                                               writer: writer, store: store,
                                               defaults: defaults, consent: consent,
                                               outbox: outbox, runLog: runLog,
                                               source: source) {
                newest = stored
            }
        }
        // 0056 — one notification, for the newest week only. A returning user
        // whose backfill writes four weeks gets one "your week is ready", not
        // four; and a failed week gets none, because a push about our own bug is
        // a push the reader cannot act on.
        if announce, let newest {
            await ReviewAnnounce.announce(newest, center: announcer)
        }
        return newest
    }

    /// One week, start to finish. Returns the stored review when it wrote one.
    @MainActor
    private static func generateWeek(close: Date,
                                     ctx: ModelContext,
                                     now: Date,
                                     writer: ReviewWriter?,
                                     store: ReviewStore,
                                     defaults: UserDefaults,
                                     consent: TelemetryConsent,
                                     outbox: ReviewOutbox,
                                     runLog: ReviewRunLog,
                                     source: ReviewRun.Source) async -> StoredReview? {
        let weekEnding = dayString(close)
        guard !store.weekExists(weekEnding),
              !outbox.isSettled(weekEnding),
              !inFlight.contains(weekEnding)
        else { return nil }
        // 0056 — the backoff. Without this every wake source retried instantly,
        // so ten launches during a provider outage made ten failing model calls.
        guard outbox.mayAttempt(weekEnding, now: now) else { return nil }
        // ...and the breaker, which bounds the same burst *across* the four weeks
        // a backfill run examines in one pass.
        guard !ProviderBreaker.isOpen else { return nil }
        inFlight.insert(weekEnding)
        defer { inFlight.remove(weekEnding) }

        // A `nil` digest is genuinely "no reaches this week" — terminal and correct.
        // A *throw* is the store failing, which must not spend the week (0051).
        let built: WeeklyDigest?
        do {
            built = try RealWeekDigest.build(ctx: ctx, now: close)
        } catch {
            FailureLog.shared.record(.reviewFetchThrew, detail: weekEnding)
            Log.review.error("week \(weekEnding, privacy: .public): digest fetch threw")
            outbox.recordRetry(weekEnding, code: "fetch_threw", now: now)
            runLog.record(week: weekEnding, source: source, outcome: .retry,
                          writer: nil, errorCode: "fetch_threw", at: now)
            return nil                      // unsettled — the next wake retries
        }
        guard var digest = built else {
            outbox.settle(weekEnding, as: .silent, now: now)   // no reaches: terminal
            FailureLog.shared.record(.reviewDigestEmpty, detail: weekEnding)
            runLog.record(week: weekEnding, source: source, outcome: .silent,
                          writer: nil, errorCode: nil, at: now)
            return nil
        }

        // 0056 — the evidence floor, hoisted. It used to live inside
        // `TemplateWriter.write`, which was the ONLY place it was checked; with
        // the template gone from this path, a two-reach week would otherwise be
        // handed to a model, which is precisely what 0038 forbade.
        guard digest.meetsEvidenceFloor else {
            outbox.settle(weekEnding, as: .silent, now: now)
            FailureLog.shared.record(.reviewBelowFloor, detail: weekEnding)
            runLog.record(week: weekEnding, source: source, outcome: .silent,
                          writer: nil, errorCode: nil, at: now)
            UsageAnalytics.shared.send(.reviewSkippedThin)
            return nil
        }

        digest.lastHeadline = store.headlineBefore(weekEnding)   // 0042's guard, wired

        switch await generate(digest: digest, close: close, now: now, writer: writer) {
        case .retry(let error):
            outbox.recordRetry(weekEnding, code: error.telemetryCode, now: now)
            runLog.record(week: weekEnding, source: source, outcome: .retry,
                          writer: writer?.name, errorCode: error.telemetryCode, at: now)
            return nil                      // unsettled — the next wake retries
        case .silent:
            outbox.settle(weekEnding, as: .silent, now: now)
            runLog.record(week: weekEnding, source: source, outcome: .silent,
                          writer: nil, errorCode: nil, at: now)
            return nil
        case .failed(let error):
            // The week is lost, and this is the one outcome worth being woken up
            // for: `reviewWeekAbandoned` is the only `.error` in the vocabulary,
            // so it lands in Sentry as an error rather than another warning.
            FailureLog.shared.record(.reviewWeekAbandoned, detail: error.telemetryCode)
            outbox.settle(weekEnding, as: .failed, code: error.telemetryCode, now: now)
            runLog.record(week: weekEnding, source: source, outcome: .failed,
                          writer: writer?.name, errorCode: error.telemetryCode, at: now)
            UsageAnalytics.shared.send(.reviewFailed)
            Log.review.error(
                "week \(weekEnding, privacy: .public) abandoned: \(error.telemetryCode, privacy: .public)")
            return nil
        case .produced(var review, let writerName):
            // 0056 — every slot comes from the model or the deck fails. The
            // per-slot template fill this replaced is what made a half-broken
            // generation render as a complete carousel (0053's discovery,
            // generalised): a deck patched from the floor looks finished, so a
            // model returning nothing useful was indistinguishable from one
            // doing its job.
            guard let deck = CardDeck.build(digest: digest, review: review) else {
                let failure = ReviewError.malformedResponse
                FailureLog.shared.record(.reviewWriterThrew, detail: failure.telemetryCode)
                Log.review.error("week \(weekEnding, privacy: .public): incomplete deck")
                if past(deadline: close, now: now) {
                    FailureLog.shared.record(.reviewWeekAbandoned, detail: failure.telemetryCode)
                    outbox.settle(weekEnding, as: .failed,
                                  code: failure.telemetryCode, now: now)
                    runLog.record(week: weekEnding, source: source, outcome: .failed,
                                  writer: writerName, errorCode: failure.telemetryCode, at: now)
                    UsageAnalytics.shared.send(.reviewFailed)
                } else {
                    outbox.recordRetry(weekEnding, code: failure.telemetryCode, now: now)
                    runLog.record(week: weekEnding, source: source, outcome: .retry,
                                  writer: writerName, errorCode: failure.telemetryCode, at: now)
                }
                return nil
            }
            review.cards = deck.copy
            review.archetype = deck.archetype.rawValue

            let stored = StoredReview(weekEnding: weekEnding, generatedAt: Date(),
                                      writer: writerName, digest: digest, review: review)
            // Settle only once the review is safely on disk (0051). A generated
            // review that fails to write and settles anyway is the worst outcome
            // available: the week is spent and the artifact is gone. A failed
            // write is retryable, exactly like a failed generation.
            do {
                try store.save(stored)
            } catch {
                FailureLog.shared.record(.reviewSaveThrew, detail: weekEnding)
                Log.review.error("week \(weekEnding, privacy: .public) generated but not saved")
                outbox.recordRetry(weekEnding, code: "save_threw", now: now)
                runLog.record(week: weekEnding, source: source, outcome: .retry,
                              writer: writerName, errorCode: "save_threw", at: now)
                return nil                  // unsettled — the next wake retries
            }
            outbox.settle(weekEnding, as: .produced, now: now)
            runLog.record(week: weekEnding, source: source, outcome: .produced,
                          writer: writerName, errorCode: nil, at: now)
            UsageAnalytics.shared.send(.reviewGenerated)
            // 0052 — the research tally, only on this path. A `.retry`, `.silent`
            // or `.failed` week must never be contributed: the corpus should not
            // contain a week the user never saw a review for. Strictly downstream
            // of the save, so a corpus failure cannot cost the user their review.
            await contributeIfConsented(ctx: ctx, close: close,
                                        defaults: defaults, consent: consent)
            return stored
        }
    }

    /// Has this week already been settled — written, correctly found to have
    /// nothing to say, or abandoned?
    @MainActor
    static func considered(_ weekEnding: String,
                           _ outbox: ReviewOutbox = .shared) -> Bool {
        outbox.isSettled(weekEnding)
    }

    /// Forget one week, so it can be generated again — used when its stored
    /// review is purged as a pre-0054 artifact (`ReviewStore.load`), and by the
    /// "Try again" affordance on a failed week.
    @MainActor
    static func unlatch(_ weekEnding: String, _ outbox: ReviewOutbox = .shared) {
        outbox.forget(weekEnding)
    }

    /// Hand the closed week's reaches to the research contribution (0052).
    ///
    /// Fetches the reaches directly rather than reading them off the digest: the
    /// digest carries *rendered prose* (`reachLog` rows, reflection transcripts),
    /// and the payload must be built from typed rows so no rendered string can
    /// reach it. Consent, redaction, and the once-per-week latch all live in
    /// `ResearchContribution`.
    @MainActor
    private static func contributeIfConsented(ctx: ModelContext,
                                              close: Date,
                                              defaults: UserDefaults,
                                              consent: TelemetryConsent) async {
        guard consent.isEnabled(.research) else { return }
        let weekStart = Calendar.current.date(byAdding: .day, value: -7, to: close)!
        let reaches: [Reach]
        do {
            reaches = try ctx.fetch(FetchDescriptor<Reach>())
        } catch {
            FailureLog.shared.record(.dataFetchThrew, detail: "research")
            return
        }
        let week = reaches.filter { $0.at >= weekStart && $0.at < close }
        await ResearchContribution.submitIfConsented(
            reaches: week, week: ResearchPayload.isoWeek(close),
            consent: consent, defaults: defaults)
    }

    /// Weeks with a generation in flight. The stored-review and latch checks
    /// alone are not enough: `generateIfDue` suspends at `writer.write`, and a
    /// second caller arriving during that suspension sees an unsaved, unlatched
    /// week and generates it again — observed with the app's `.task` and
    /// `TargetsListView`'s racing on launch. Harmless with the offline template,
    /// but a second paid model call and a second banner once the AI writer
    /// ships. Every access is `@MainActor`, so insert-then-await is atomic
    /// against other callers.
    @MainActor
    private static var inFlight: Set<String> = []

    /// Re-open a failed week for one more attempt, clearing its backoff — the
    /// "Try again" affordance (0056). Not DEBUG: a user told their week could
    /// not be written needs some way to act on it once the outage is over.
    @MainActor
    static func retry(_ weekEnding: String, outbox: ReviewOutbox = .shared) {
        outbox.retryNow(weekEnding)
        ProviderBreaker.reset()
    }

    #if DEBUG
    /// Forget every settled week so the closed week regenerates — the
    /// `-previewWeeklyBackground` affordance, not a shipping path.
    ///
    /// **Not sufficient on its own** to force a regeneration: `generateIfDue`
    /// refuses a week that already has a stored review, so use
    /// `forgetClosedWeek` when you want the week actually rewritten (0053).
    @MainActor
    static func forgetConsideredWeek(outbox: ReviewOutbox = .shared) {
        for week in outbox.records.keys { outbox.forget(week) }
    }

    /// Forget the settled state **and** discard the stored review, so the next
    /// `generateIfDue` genuinely regenerates the closed week. This is what the
    /// pilot affordances need: a week already written would otherwise stand
    /// forever, and every subsequent run would re-present it while looking like
    /// it had generated something.
    @MainActor
    static func forgetClosedWeek(now: Date = Date(),
                                 store: ReviewStore = .shared,
                                 outbox: ReviewOutbox = .shared) {
        forgetConsideredWeek(outbox: outbox)
        ProviderBreaker.reset()
        guard let close = lastClose(now: now) else { return }
        store.forget(dayString(close))
    }
    #endif


    private static func dayString(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}

/// Routes a review into the wrapped cover from the home entry point.
@MainActor
@Observable
final class WrappedReviewRouter {
    static let shared = WrappedReviewRouter()
    /// Not private since 0056: the notification tap routing is testable only if
    /// a test can hand it a router that is not the app-wide singleton.
    init() {}

    var presented: StoredReview?
    /// Debug affordance: which card the cover opens on (nil = the hero).
    var startCard: CardKind?

    func present(_ review: StoredReview, startAt: CardKind? = nil) {
        startCard = startAt
        presented = review
        // markViewed + the opened-analytics event moved into WrappedReviewView
        // (0054 review, pass 2): firing them here spent the unread dot and
        // counted a "view" before the app lock had admitted anyone.
    }

    func presentLatest() {
        if let latest = ReviewStore.shared.latest { present(latest) }
    }

    func dismiss() { presented = nil }
}
