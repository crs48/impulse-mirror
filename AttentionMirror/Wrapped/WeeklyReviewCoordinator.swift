import Foundation
import SwiftData
import UserNotifications
import Observation

/// The weekly close-out (0045). A week closes Sunday at 18:00 local; the
/// review generates on the first app-foreground after that (the client runs
/// the clock, 0038 — no server, no background daemon), and one repeating
/// Sunday-evening notification says it is ready.
///
/// Today's writer is the TemplateWriter with deck slots: deterministic,
/// offline, nothing leaves the device. The AI writers slot in behind the same
/// stored shape once 0043/0044's entitlement path ships.
enum WeeklyReviewCoordinator {
    static let closeHour = 18       // Sunday 6pm: the week is over
    static let notifyHour = 19      // Sunday 7pm: "your week is ready"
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

    /// Generate the closed week's review if it hasn't been considered yet.
    /// Returns the stored review when one was produced. A below-floor week
    /// produces nothing, and that is the correct output (0038) — the week is
    /// latched so it isn't re-examined on every foreground.
    @MainActor
    @discardableResult
    static func generateIfDue(ctx: ModelContext, now: Date = Date()) async -> StoredReview? {
        guard let close = lastClose(now: now) else { return nil }
        let weekEnding = dayString(close)
        let store = ReviewStore.shared
        guard store.review(for: weekEnding) == nil,
              UserDefaults.standard.string(forKey: consideredKey) != weekEnding
        else { return nil }
        UserDefaults.standard.set(weekEnding, forKey: consideredKey)

        guard var digest = RealWeekDigest.build(ctx: ctx, now: close) else { return nil }
        digest.lastHeadline = store.headlineBefore(weekEnding)   // 0042's guard, wired

        guard var review = try? await TemplateWriter().write(digest) else { return nil }
        let manifest = CardComposer.manifest(for: digest)
        let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
        review.cards = deck.copy
        review.archetype = deck.archetype.rawValue

        let stored = StoredReview(weekEnding: weekEnding, generatedAt: Date(),
                                  writer: "template", digest: digest, review: review)
        store.save(stored)
        return stored
    }

    /// The repeating Sunday-evening notification. Registered whenever the app
    /// is already authorized for notifications (the check-ins flow owns the
    /// permission ask); replaces itself by identifier, so it never stacks.
    static func scheduleSundayNotification() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized
        else { return }

        let content = UNMutableNotificationContent()
        content.title = "Your week is ready"
        content.body = "Reaches counted, threads found, cards dealt. Come see the mirror."
        content.userInfo = ["weeklyReview": true]

        var comps = DateComponents()
        comps.weekday = 1          // Sunday
        comps.hour = notifyHour
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        let request = UNNotificationRequest(identifier: "weekly-review",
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
    }

    func presentLatest() {
        if let latest = ReviewStore.shared.latest { present(latest) }
    }

    func dismiss() { presented = nil }
}
