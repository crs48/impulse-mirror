import Foundation
import SwiftData
import Observation

/// The weekly close-out (0045, rescheduled by 0050, denotified by 0054). A week
/// closes Sunday at 18:00 local. Opportunistic wake sources race to generate the
/// closed week — the background pre-warm (`BackgroundReviewTask`) and the next
/// app-foreground — and the home screen's review row (with its unviewed dot) is
/// how the result is discovered. There are no notifications: 0054 removed the
/// announce/backstop layer along with the permission ask that never shipped.
///
/// Today's writer is the TemplateWriter with deck slots: deterministic, offline,
/// nothing leaves the device. The AI writers slot in behind the same
/// `ReviewWriter` parameter once 0043/0044's entitlement path ships.
enum WeeklyReviewCoordinator {
    static let closeHour = 18       // Sunday 6pm: the week is over
    /// How long past the close we keep retrying a failed generation before
    /// falling to the offline floor (0050). ~Monday 09:00 local: late enough
    /// that a flaky Sunday evening gets several more chances, early enough that
    /// the review is waiting when the week starts.
    static let deadlineHours = 15
    static let consideredKey = "wrapped.lastConsideredWeek"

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

    /// What one generation run concluded. The distinction that matters is
    /// `silent` vs `retry`: a below-floor week is a **terminal** correct answer
    /// and latches, while a transport failure must leave the week open so the
    /// next wake source tries again (0050 — the pre-0050 code latched both and
    /// permanently lost a week to one offline moment).
    enum GenerationOutcome: Equatable {
        case produced(WeeklyReview, writer: String)
        case silent
        case retry
    }

    /// The retry-and-fallback policy for an already-built digest. Free of
    /// SwiftData and the store singleton so every failure edge is unit testable.
    static func generate(digest: WeeklyDigest,
                         close: Date,
                         now: Date,
                         writer: ReviewWriter) async -> GenerationOutcome {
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
    /// Returns the stored review when one was written. A below-floor week
    /// produces nothing, and that is the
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
        guard !store.weekExists(weekEnding),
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

        switch await generate(digest: digest, close: close, now: now, writer: writer) {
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

    #if DEBUG
    /// Forget the latch so the closed week regenerates — the
    /// `-previewWeeklyBackground` affordance, not a shipping path.
    static func forgetConsideredWeek(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: consideredKey)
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
    private init() {}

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
