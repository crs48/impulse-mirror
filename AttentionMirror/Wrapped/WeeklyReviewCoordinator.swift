import Foundation
import SwiftData
import UserNotifications
import Observation

/// The SwiftData reach row, named unambiguously.
///
/// `WeeklyReviewCoordinator.Attempt` (the generation outcome) used to shadow the
/// old top-level `Attempt` @Model inside the enum's scope; post-0045 the model is
/// `Reach`, which doesn't collide, but the alias keeps the call sites explicit
/// about which "reach" they mean.
private typealias ReachRow = Reach

/// The weekly close-out (0045, rescheduled by 0050). A week closes Sunday at
/// 18:00 local. Several opportunistic wake sources race to generate the closed
/// week — the background pre-warm (`BackgroundReviewTask`), the next
/// app-foreground, and a tapped notification — and whichever wins **announces**
/// the result, so the banner carries the real headline instead of a promise.
///
/// iOS has no cron, so nothing here is a schedule. `scheduleBackstop()` keeps a
/// repeating Sunday-19:00 notification as the floor: if no wake source ran, the
/// backstop fires with deliberately weak copy and generation happens on the tap,
/// exactly as it did before 0050. Success cancels it.
///
/// Today's writer is the TemplateWriter with deck slots: deterministic, offline,
/// nothing leaves the device. The AI writers slot in behind the same
/// `ReviewWriter` parameter once 0043/0044's entitlement path ships.
enum WeeklyReviewCoordinator {
    static let closeHour = 18       // Sunday 6pm: the week is over
    static let notifyHour = 19      // Sunday 7pm: the backstop's hour
    /// How long past the close we keep retrying a failed generation before
    /// falling to the offline floor (0050). ~Monday 09:00 local: late enough
    /// that a flaky Sunday evening gets several more chances, early enough that
    /// the review is waiting when the week starts.
    static let deadlineHours = 15
    /// The repeating Sunday notification's identifier. Stable, so re-adding
    /// replaces it instead of stacking — and so `announce` can cancel it.
    static let backstopId = "weekly-review"
    private static let consideredKey = "wrapped.lastConsideredWeek"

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

    /// What one generation attempt concluded. The distinction that matters is
    /// `silent` vs `retry`: a below-floor week is a **terminal** correct answer
    /// and latches, while a transport failure must leave the week open so the
    /// next wake source tries again (0050 — the pre-0050 code latched both and
    /// permanently lost a week to one offline moment).
    enum Attempt: Equatable {
        case produced(WeeklyReview, writer: String)
        case silent
        case retry
    }

    /// The retry-and-fallback policy for an already-built digest. Free of
    /// SwiftData and the store singleton so every failure edge is unit testable.
    static func attempt(digest: WeeklyDigest,
                        close: Date,
                        now: Date,
                        writer: ReviewWriter) async -> Attempt {
        do {
            return .produced(try await writer.write(digest), writer: writer.name)
        } catch ReviewError.belowEvidenceFloor {
            return .silent                      // the correct output (0038)
        } catch {
            // Retryable: transport, quota, a completion truncated mid-JSON.
            // Past the deadline the offline floor beats saying nothing — the
            // digest is already a complete, true report (0038's Failed → Ready).
            guard now >= close.addingTimeInterval(TimeInterval(deadlineHours * 3600))
            else { return .retry }
            let floor = TemplateWriter()
            guard let review = try? await floor.write(digest) else { return .silent }
            return .produced(review, writer: floor.name)
        }
    }

    /// Generate the closed week's review if it hasn't been produced yet.
    /// Returns the stored review when one was written — the caller passes that
    /// to `announce`. A below-floor week produces nothing, and that is the
    /// correct output (0038); the week latches so it isn't re-examined on every
    /// foreground. A *failed* week does not latch.
    @MainActor
    @discardableResult
    static func generateIfDue(ctx: ModelContext,
                              now: Date = Date(),
                              writer: ReviewWriter = TemplateWriter(),
                              store: ReviewStore = .shared,
                              defaults: UserDefaults = .standard,
                              consent: TelemetryConsent = .shared) async -> StoredReview? {
        guard let close = lastClose(now: now) else { return nil }
        let weekEnding = dayString(close)
        guard store.review(for: weekEnding) == nil,
              defaults.string(forKey: consideredKey) != weekEnding,
              !inFlight.contains(weekEnding)
        else { return nil }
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
            return nil                      // latch untouched — the next wake retries
        }
        guard var digest = built else {
            latch(weekEnding, defaults)     // no reaches at all: terminal, silent
            FailureLog.shared.record(.reviewDigestEmpty, detail: weekEnding)
            return nil
        }
        digest.lastHeadline = store.headlineBefore(weekEnding)   // 0042's guard, wired

        switch await attempt(digest: digest, close: close, now: now, writer: writer) {
        case .retry:
            return nil                      // latch untouched — the next wake retries
        case .silent:
            latch(weekEnding, defaults)
            return nil
        case .produced(var review, let writerName):
            // Model copy where the writer supplied it, template copy in every
            // other slot, so the carousel never renders a hole (0045).
            let deck = CardDeck.build(digest: digest, review: review)
            review.cards = deck.copy
            review.archetype = deck.archetype.rawValue

            let stored = StoredReview(weekEnding: weekEnding, generatedAt: Date(),
                                      writer: writerName, digest: digest, review: review)
            // Latch only once the review is safely on disk (0051). A generated
            // review that fails to write and latches anyway is the worst outcome
            // available: the week is spent and the artifact is gone. A failed
            // write is retryable, exactly like a failed generation.
            do {
                try store.save(stored)
            } catch {
                FailureLog.shared.record(.reviewSaveThrew, detail: weekEnding)
                Log.review.error("week \(weekEnding, privacy: .public) generated but not saved")
                return nil                  // latch untouched — the next wake retries
            }
            latch(weekEnding, defaults)
            // 0052 — the research tally, only on this path. A `.retry` or `.silent`
            // week must never be contributed: the corpus should not contain a week
            // the user never saw a review for. Strictly downstream of the save, so
            // a corpus failure cannot cost the user their review.
            await contributeIfConsented(ctx: ctx, close: close,
                                        defaults: defaults, consent: consent)
            return stored
        }
    }

    private static func latch(_ weekEnding: String, _ defaults: UserDefaults) {
        defaults.set(weekEnding, forKey: consideredKey)
    }

    /// Hand the closed week's reaches to the research contribution (0052).
    ///
    /// Fetches the attempts directly rather than reading them off the digest: the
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
        let attempts: [ReachRow]
        do {
            attempts = try ctx.fetch(FetchDescriptor<ReachRow>())
        } catch {
            FailureLog.shared.record(.dataFetchThrew, detail: "research")
            return
        }
        let week = attempts.filter { $0.at >= weekStart && $0.at < close }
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

    #if DEBUG
    /// Forget the latch so the closed week regenerates — the
    /// `-previewWeeklyBackground` affordance, not a shipping path.
    ///
    /// **Not sufficient on its own** to force a regeneration: `generateIfDue`
    /// refuses a week that already has a stored review, so use
    /// `forgetClosedWeek` when you want the week actually rewritten (0053).
    static func forgetConsideredWeek(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: consideredKey)
    }

    /// Forget the latch **and** discard the stored review, so the next
    /// `generateIfDue` genuinely regenerates the closed week. This is what the
    /// pilot affordances need: a week written by the template floor before a
    /// desk key existed would otherwise stand forever, and every subsequent run
    /// would re-present it while looking like it had generated something.
    @MainActor
    static func forgetClosedWeek(now: Date = Date(),
                                 store: ReviewStore = .shared,
                                 defaults: UserDefaults = .standard) {
        forgetConsideredWeek(defaults: defaults)
        guard let close = lastClose(now: now) else { return }
        store.forget(dayString(close))
    }
    #endif

    // MARK: - Announcing

    /// What to say about a freshly generated review, and when — pure, so the
    /// rule is testable without a notification center (0050).
    ///
    /// Nothing generated means nothing to say: a below-floor week stays silent.
    /// Quiet hours don't cancel the announcement, they **delay** it, because the
    /// pre-warm's natural window is overnight-and-charging and a 3am buzz is not
    /// the experience this feature is for.
    static func announcement(for stored: StoredReview?,
                             now: Date = Date()) -> (body: String, at: Date?)? {
        guard let stored else { return nil }
        let body = stored.review.headline.isEmpty
            ? "Reaches counted, threads found, cards dealt."
            : stored.review.headline
        return (body, QuietHours.isQuiet(now) ? QuietHours.end(after: now) : nil)
    }

    static let announceTitle = "Your week is ready"

    /// Whether re-adding the repeating backstop is safe right now (0050).
    ///
    /// False only inside one narrow window: the closed week already has a
    /// review — so `announce` cancelled the backstop and posted the real
    /// banner — but today's 19:00 has not passed yet. Re-adding a repeating
    /// Sunday-19:00 trigger at 18:15 fires it again at 19:00 the same evening,
    /// a weaker duplicate 45 minutes behind the real thing. Once 19:00 is past,
    /// the next occurrence is a week out and arming is right again.
    static func shouldArmBackstop(now: Date,
                                  hasReviewForLastClose: Bool,
                                  calendar: Calendar = .current) -> Bool {
        guard hasReviewForLastClose,
              let close = lastClose(now: now, calendar: calendar)
        else { return true }
        var comps = calendar.dateComponents([.year, .month, .day], from: close)
        comps.hour = notifyHour
        guard let fires = calendar.date(from: comps) else { return true }
        return now >= fires
    }

    /// The notification as an **output** of generation (0050): cancel the
    /// backstop so it can't contradict us, then — if there is something to
    /// show — post a banner carrying the review's own headline.
    static func announce(_ stored: StoredReview?,
                         now: Date = Date(),
                         center: UNUserNotificationCenter = .current()) async {
        guard let stored,
              let (body, at) = announcement(for: stored, now: now),
              await center.notificationSettings().authorizationStatus == .authorized
        else { return }
        // Cancel only when we actually have something to say. Cancelling on an
        // empty result would drop the floor for a user who never foregrounds
        // again — the backstop is the one notification that survives that.
        center.removePendingNotificationRequests(withIdentifiers: [backstopId])

        let content = UNMutableNotificationContent()
        content.title = announceTitle
        content.body = body                     // verbatim digest facts
        // The week, so a tap opens *that* review rather than whatever is latest
        // (0042's history layer will have more than one).
        content.userInfo = ["weeklyReview": true, "weekEnding": stored.weekEnding]

        // A nil trigger delivers immediately, which is the whole point: the
        // review is already on disk by the time this lands.
        let trigger = at.map {
            UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, $0.timeIntervalSince(now)), repeats: false)
        }
        try? await center.add(UNNotificationRequest(
            identifier: "weekly-review-\(stored.weekEnding)",
            content: content, trigger: trigger))
    }

    /// The backstop: a repeating Sunday-evening notification for the case where
    /// no wake source ran. Registered whenever the app is already authorized for
    /// notifications (the check-ins flow owns the permission ask); replaces
    /// itself by identifier, so it never stacks.
    ///
    /// Its copy claims **nothing about content**, because at scheduling time we
    /// do not know whether the coming week will have a review — that is what
    /// `announce` is for.
    ///
    /// Repeating, so a user who opens the app once keeps getting a Sunday nudge
    /// forever. The cost of `repeats: true` is that a repeating trigger cannot
    /// skip a single occurrence, so `shouldArmBackstop` holds it back inside the
    /// window where re-arming would double up on a review already announced.
    static func scheduleBackstop(now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let announced = await MainActor.run {
            lastClose(now: now).map { ReviewStore.shared.review(for: dayString($0)) != nil }
                ?? false
        }
        guard await center.notificationSettings().authorizationStatus == .authorized,
              shouldArmBackstop(now: now, hasReviewForLastClose: announced)
        else { return }

        let content = UNMutableNotificationContent()
        content.title = announceTitle
        content.body = "Come see the mirror."
        content.userInfo = ["weeklyReview": true]

        var comps = DateComponents()
        comps.weekday = 1          // Sunday
        comps.hour = notifyHour
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        let request = UNNotificationRequest(identifier: backstopId,
                                            content: content, trigger: trigger)
        try? await center.add(request)
    }

    private static func dayString(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}

/// Routes a review into the wrapped cover: from the home entry point, or from
/// a tapped Sunday notification.
@MainActor
@Observable
final class WrappedReviewRouter {
    static let shared = WrappedReviewRouter()
    private init() {}

    var presented: StoredReview?
    /// Debug affordance: which card the cover opens on (nil = the hero).
    var startCard: CardKind?

    func present(_ review: StoredReview, startAt: CardKind? = nil) {
        ReviewStore.shared.markViewed(review.weekEnding)
        startCard = startAt
        presented = review
        // 0052 — "is the weekly review ever actually opened?" is the product
        // question 0045 could not answer. A count, with no week attached.
        UsageAnalytics.shared.send(.weeklyReviewOpened)
    }

    /// The week a notification named, falling back to the newest stored review
    /// (the backstop carries no week, and 0042's history will have several).
    func present(weekEnding: String?) {
        if let weekEnding, let stored = ReviewStore.shared.review(for: weekEnding) {
            present(stored)
        } else {
            presentLatest()
        }
    }

    func presentLatest() {
        if let latest = ReviewStore.shared.latest { present(latest) }
    }

    func dismiss() { presented = nil }
}
