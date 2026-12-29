#if os(iOS)
import Foundation
import SwiftData
import UIKit
import UserNotifications

/// The Minimal style's push notification (0090), and since 0094 the one a
/// Standard mirror sends while its screen is cooling down: posting, hygiene,
/// and what to do with a response.
///
/// The whole reflection can happen here. A press-and-hold reveals an inline
/// reply field whose words are written straight to the store in the
/// background; a tap on the body opens the reflection screen with the buttons
/// that answer this question already up (0094). Either way the app never takes
/// the screen unless the user asks it to, which is the entire point of the
/// style.
///
/// **A sibling of `CloseReflectNotice` (0087), not a reuse of it.** That one
/// is DEBUG-only, iOS-only, and about *closes*: its guard exists because a
/// close is ambiguous (the switcher, the lock, our own intercept backgrounding
/// the target). An open is not ambiguous — the gate has already decided this
/// fire earns a question — so there is no `minSession`, no staleness cap, and
/// no phantom to absorb. When 0087 graduates the two files collapse into one;
/// until then the duplication is deliberate, because merging a shipping path
/// into a parked prototype would put the prototype in the shipping build.
enum OpenReflectNotice {
    static let categoryId = "OPEN_REFLECT"
    static let replyActionId = "openReflect.reply"

    /// `userInfo` keys. Values are strings (the `NotificationScheduling`
    /// contract), so the reach id crosses as its UUID string.
    static let targetKey = "openReflect.target"
    static let reachKey = "openReflect.reach"

    /// One identifier per target: a repost REPLACES the delivered question,
    /// so a mirror can never owe more than one, and the worst case across the
    /// device is one card per mirror that asks.
    static func identifier(for targetId: UUID) -> String {
        "openReflect.\(targetId.uuidString)"
    }

    /// This style's category, for the ONE registration call at delegate
    /// install: `setNotificationCategories` replaces the whole set, so the
    /// pieces hand their categories up rather than each registering. It must
    /// be in place before launch finishes — a response that cold-starts the
    /// app resolves its category from what is already registered.
    static func category() -> UNNotificationCategory {
        // ONE action, the reply field — 0087's finding, unchanged: expanded
        // notification actions all render alike, so canned answers beside a
        // reply button read as noise. Cheap answers live in the tapped-through
        // screen's drawer, where chips look like chips.
        let reply = UNTextInputNotificationAction(
            identifier: replyActionId,
            title: "Reflect",
            options: [],                       // background — never foregrounds
            textInputButtonTitle: "Save",
            textInputPlaceholder: QuickReflectionCopy.placeholder)
        return UNNotificationCategory(identifier: categoryId,
                                      actions: [reply],
                                      intentIdentifiers: [])
    }

    // MARK: - The question

    /// The title names what this notification IS, not which app it is about
    /// (Ananta, 2026-09-07): the app's name up there reads as a notification
    /// *from that app*. It is also the Shortcuts action's own name, which is
    /// the one place a curious user has already met these words.
    static let questionTitle = "Reflect before opening"

    /// The body is the app's own question, verbatim from the screen
    /// (`QuickReflectionCopy`). ONE source: a notification that asked a
    /// slightly different question would be a second question the product
    /// does not have.
    static func questionBody(targetName: String) -> String {
        QuickReflectionCopy.prompt(app: targetName)
    }

    static func questionUserInfo(targetId: UUID, reachId: UUID?) -> [String: String] {
        var info = [targetKey: targetId.uuidString]
        if let reachId { info[reachKey] = reachId.uuidString }
        return info
    }

    /// Post the question. Returns whether anything was actually delivered, so
    /// a caller can record the outcome honestly.
    @discardableResult
    static func post(targetId: UUID, targetName: String, reachId: UUID?,
                     center: NotificationScheduling = SystemNotificationCenter()) async -> Bool {
        // Not `ensureQuietAuthorization` (0087's shared story): provisional
        // delivery is Notification Center only, and a question about the app
        // you are opening *right now* that never shows a banner is the same
        // as no question at all. The gate only answers `.notify` where a real
        // alert ask was granted (`NotificationAccess`), so by now this is
        // normally authorized.
        guard await center.authorizationStatus() == .authorized else { return false }
        await center.post(
            identifier: identifier(for: targetId),
            title: questionTitle,
            body: questionBody(targetName: targetName),
            category: categoryId,
            userInfo: questionUserInfo(targetId: targetId, reachId: reachId))
        Log.interception.notice("open question posted")
        return true
    }

    // MARK: - Hygiene

    /// How long an unanswered question stays deliverable. Longer than the
    /// close side's 30 seconds (0087) because this one is about a session the
    /// user is *inside*: answering ten minutes into a scroll is still an
    /// answer about this open. Past that it is a card about a session that has
    /// ended.
    ///
    /// iOS offers no true TTL on a local notification, so expiry is LAZY,
    /// swept whenever our code runs — the app coming active, or any fire on
    /// any mirror. Until one of those happens the card can still sit on the
    /// lock screen; that is the platform's ceiling, not a choice.
    static let questionTTL: TimeInterval = 10 * 60

    static func expireStaleQuestions(now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let stale = delivered
                .filter { $0.request.content.categoryIdentifier == categoryId
                          && now.timeIntervalSince($0.date) > questionTTL }
                .map(\.request.identifier)
            guard !stale.isEmpty else { return }
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }
    }

    /// Housekeeping for a mirror leaving the tracked set (`Target.pruneResidue`),
    /// and for a mirror whose style changes (`MirrorStyleWriter`): a question
    /// already delivered would otherwise still be answerable, writing words for
    /// a style the user has just turned off. And for one whose reflection screen
    /// is going up (`ReflectionRouter.begin`, 0094), or the mirror asks twice.
    static func clearPending(targetId: UUID) {
        withdraw(identifier(for: targetId))
    }

    /// Both delivered and pending are swept, because a repost can race either.
    /// Replaced by the tests, whose host is allowed no notifications to sweep.
    static var withdraw: (String) -> Void = { id in
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [id])
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    // MARK: - Responses

    /// Act on a response. Factored off the delegate plumbing (the
    /// `ReviewNotificationDelegate.route` precedent) so the rules are testable
    /// without a `UNNotificationResponse`, which cannot be constructed.
    /// Returns whether the response was ours and handled.
    @MainActor
    @discardableResult
    static func handle(actionIdentifier: String, userText: String?,
                       userInfo: [AnyHashable: Any],
                       ctx: ModelContext? = nil) -> Bool {
        let ctx = ctx ?? AppDatabase.shared.context
        guard let raw = userInfo[targetKey] as? String,
              let targetId = UUID(uuidString: raw) else { return false }
        let reachId = (userInfo[reachKey] as? String).flatMap(UUID.init(uuidString:))

        switch actionIdentifier {
        case replyActionId:
            let words = (userText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return true }   // an empty reply saves nothing
            save(words, reachId: reachId, targetId: targetId, ctx: ctx)
            return true
        case UNNotificationDefaultActionIdentifier:
            // The body tap: the app is foregrounding because the user chose
            // it. Presented through `ScenePresenter` (0087's device find): a
            // cover presented before the scene is active wedges, so the
            // presenter owns the whole dance.
            //
            // `.beforeOpening` throughout — the ORDINARY intercept face, with
            // its hand-off back to the app intact. This is an open, and the
            // user is (probably) still inside the app it asks about.
            //
            // One thing is different, and `fromNotification` is what says so
            // (0094): the drawer is up as it arrives, on the question they just
            // read. The empty page they got before did not invite an answer.
            //
            // `onGiveUp` is not optional here (review, 2026-09-07): past the
            // presenter's budget the tap is dropped, and a tap that does
            // nothing and says nothing is the worst shape a bug can take.
            // `CloseReflectNotice` records this case too; it has a developer
            // row to record into and this does not, so it goes to the log.
            ScenePresenter.whenActive(onGiveUp: {
                Log.interception.notice("open question tapped, scene never became active")
            }) {
                ReflectionRouter.shared.begin(targetId: targetId,
                                              surface: Surface.appIntent.rawValue,
                                              reachId: reachId,
                                              fromNotification: true)
            }
            return true
        default:
            return true                                 // dismissed; nothing to do
        }
    }

    /// The background write: the words go onto the reach the notification was
    /// posted for. One row per open, which is the whole reason its id rides in
    /// `userInfo`.
    ///
    /// A missing row — the mirror was removed while the question sat in
    /// Notification Center — drops the write silently. The response was still
    /// "ours", which is `handle`'s only contract.
    @MainActor
    private static func save(_ words: String, reachId: UUID?, targetId: UUID,
                             ctx: ModelContext) {
        guard let reachId else { return }
        var d = FetchDescriptor<Reach>(predicate: #Predicate { $0.id == reachId })
        d.fetchLimit = 1
        guard let reach = (try? ctx.fetch(d))?.first,
              reach.target?.isTracked == true else { return }
        // Idempotent-ish by construction: iOS delivers one response per
        // action, and a second reply to the same card is not reachable. If it
        // ever were, the later words simply replace the earlier ones on the
        // same row rather than minting a second reach.
        reach.reflection = words
        reach.inputMethod = InputMethod.typed.rawValue
        try? ctx.save()
        Log.interception.notice("open reflection saved from the notification")
    }
}
#endif
