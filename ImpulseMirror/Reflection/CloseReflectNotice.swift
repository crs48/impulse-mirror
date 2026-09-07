#if DEBUG && os(iOS)
import Foundation
import SwiftData
import UIKit
import UserNotifications

/// The quiet session question (0087): posting, hygiene, and what to do with a
/// response. The whole reflection can happen here — an inline reply is
/// written straight to the store in the background, and only a tap on the
/// body opens the app.
///
/// Rides `ReviewAnnounce`'s designed permission story: `.provisional`, no
/// prompt, quiet delivery. DEBUG-only with the rest of the close side.
enum CloseReflectNotice {
    static let categoryId = "CLOSE_REFLECT"
    static let replyActionId = "closeReflect.reply"

    /// `userInfo` keys. Values are strings (the `NotificationScheduling`
    /// contract), so the date crosses as a unix-seconds string.
    static let targetKey = "closeReflect.target"
    static let closedAtKey = "closeReflect.closedAt"

    /// One identifier per target: a repost REPLACES the delivered question,
    /// so a mirror can never owe more than one, and the worst case across the
    /// device is one card per tracked mirror.
    static func identifier(for targetId: UUID) -> String {
        "closeReflect.\(targetId.uuidString)"
    }

    /// This prototype's categories, for the ONE registration call at delegate
    /// install (0088 made it one: `setNotificationCategories` replaces the
    /// whole set, so two callers unregister each other). Registration must
    /// still happen before launch finishes — a response that cold-starts the
    /// app resolves its category from what is already registered.
    static func categories() -> Set<UNNotificationCategory> {
        // ONE action (Ananta, device test): the reply field. The one-tap
        // answer buttons went — expanded-notification actions all render
        // alike, so three canned answers were indistinguishable from the
        // reply button and read as noise. Cheap answers live in the
        // tapped-through screen's drawer, where chips look like chips.
        let reply = UNTextInputNotificationAction(
            identifier: replyActionId,
            title: "Reflect",
            options: [],                       // background — never foregrounds
            textInputButtonTitle: "Save",
            textInputPlaceholder: QuickReflectionCopy.replyPlaceholder)
        return [UNNotificationCategory(identifier: categoryId,
                                       actions: [reply],
                                       intentIdentifiers: [])]
    }

    /// The full-delivery ask (0087, device test): provisional's quiet
    /// delivery lands in Notification Center only — no banner, no lock
    /// screen — which for the session question is close to invisible. The
    /// mode toggle turning ON is the one moment the user has just opted into
    /// a notification-based feature, so that is when this asks for real
    /// alert delivery (alert only: the content sets no sound). 0054's
    /// condition — notifications return deliberately, with the ask designed
    /// in — is met by the ask having exactly this trigger.
    ///
    /// KNOW THE STAKES (0087 review): authorization is app-wide. Declining
    /// this prompt sets `.denied`, which revokes the provisional delivery
    /// the weekly review's announcements already ride — there is no
    /// "degrade to quiet" on a decline; that is Apple's model, not ours.
    /// So the prompt is shown AT MOST ONCE, ever (a persisted asked-latch):
    /// a `.provisional` device would otherwise re-see the full prompt on
    /// every re-toggle, re-rolling app-wide dice each time.
    static let alertAskedKey = "closeReflect.alertAsked"

    static func requestAlertDelivery() async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .notDetermined || status == .provisional,
              !UserDefaults.standard.bool(forKey: alertAskedKey) else { return }
        _ = try? await center.requestAuthorization(options: [.alert])
        // Latched AFTER the request resolves (0087 review pass 4): burning
        // it first meant a process death or thrown request consumed the
        // once-ever ask with no prompt ever shown, leaving the device
        // quiet-only forever with nothing explaining why. Two rapid
        // toggles can now race into two requests; the system coalesces
        // concurrent authorization asks into one prompt, so "at most once"
        // still holds where it matters — the user sees one dialog.
        UserDefaults.standard.set(true, forKey: alertAskedKey)
    }

    /// Post the question, via `ensureQuietAuthorization` — the one designed
    /// permission story (`NotificationScheduling`), shared with
    /// `ReviewAnnounce.announce`. Returns whether anything was actually
    /// posted, so the caller stamps its debounce only for a delivered
    /// question.
    /// The question's copy, ONE source (0087 review): the preview affordance
    /// posts through these too, so the headless tap-through always exercises
    /// exactly what production posts. Short on purpose (device test, Ananta):
    /// the full question lives on the tapped-through screen; a notification
    /// carries a verb and a name. No em dashes, per the copy rule.
    static func questionTitle(targetName: String) -> String { "Reflect on \(targetName)" }
    static let questionBody = "What did you notice?"
    /// The wire format `handle` parses; the third writer (the preview) must
    /// not drift from it.
    static func questionUserInfo(targetId: UUID, closedAt: Date) -> [String: String] {
        [targetKey: targetId.uuidString,
         closedAtKey: String(closedAt.timeIntervalSince1970)]
    }

    @discardableResult
    static func post(targetId: UUID, targetName: String, closedAt: Date = Date(),
                     center: NotificationScheduling = SystemNotificationCenter()) async -> Bool {
        guard await center.ensureQuietAuthorization() else { return false }
        await center.post(
            identifier: identifier(for: targetId),
            title: questionTitle(targetName: targetName),
            body: questionBody,
            category: categoryId,
            userInfo: questionUserInfo(targetId: targetId, closedAt: closedAt))
        Log.interception.notice("close question posted")
        return true
    }

    /// The clear, for `Target.pruneResidue` on untrack — and the single home
    /// of the delivered+pending sweep (a repost racing a removal could leave
    /// one pending, so both are swept). Deliberately NOT called from any open
    /// path (appendage design, 2026-08-28): an unanswered question simply
    /// waits until the next close replaces it, answering removes it, expiry
    /// sweeps it, or the mirror is untracked.
    static func clearPending(targetId: UUID) {
        let id = identifier(for: targetId)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [id])
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    /// How long an unanswered question stays deliverable (0087, Ananta): a
    /// session note is about "just now", so the moment has passed almost
    /// immediately — answer it off the banner or not at all. iOS offers no
    /// true TTL on a local notification, so expiry is LAZY, swept whenever
    /// our code runs — the app coming active, or any close intent firing.
    /// Until one of those happens the card can still sit on the lock screen;
    /// that is the platform's ceiling, not a choice.
    static let questionTTL: TimeInterval = 30

    /// Remove EVERY delivered question, whatever its age (0087 review pass
    /// 4): the toggle-off path needs this, because `expireStaleQuestions`
    /// spares anything younger than the TTL, and once the mode is off no
    /// later sweep runs — a sub-TTL question would sit in Notification
    /// Center forever, still writing rows if answered. A reply that RACES
    /// the toggle by milliseconds still lands, deliberately: it describes a
    /// real session that ended while the feature was on.
    static func clearAllQuestions() {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let ours = delivered
                .filter { $0.request.content.categoryIdentifier == categoryId }
                .map(\.request.identifier)
            guard !ours.isEmpty else { return }
            center.removeDeliveredNotifications(withIdentifiers: ours)
        }
    }

    /// Remove every delivered question older than `questionTTL`. Cheap and
    /// fire-and-forget; reads only our own category.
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

    /// Act on a response to the question. Factored off the delegate plumbing
    /// (the `ReviewNotificationDelegate.route` precedent) so the rules are
    /// testable without a `UNNotificationResponse`, which cannot be
    /// constructed. Returns whether the response was ours and handled.
    ///
    /// The row's `at` is the CLOSE time from `userInfo`, not now: a reply an
    /// hour later still journals against the session it describes.
    /// `ctx` is injectable so `CloseReflectTests` can drive the whole thing
    /// against an in-memory store; the delegate passes nothing and gets the
    /// live one. Nil-defaulted rather than `= AppDatabase.shared.context`
    /// because default arguments evaluate outside the actor (the same note as
    /// `ProBeta.shippedHash`).
    @MainActor
    @discardableResult
    static func handle(actionIdentifier: String, userText: String?,
                       userInfo: [AnyHashable: Any],
                       ctx: ModelContext? = nil) -> Bool {
        let ctx = ctx ?? AppDatabase.shared.context
        guard let raw = userInfo[targetKey] as? String,
              let targetId = UUID(uuidString: raw) else { return false }
        let closedAt = (userInfo[closedAtKey] as? String)
            .flatMap(TimeInterval.init)
            .map(Date.init(timeIntervalSince1970:)) ?? Date()

        switch actionIdentifier {
        case replyActionId:
            let words = (userText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return true }   // an empty reply saves nothing
            save(words, method: .typed, targetId: targetId, at: closedAt, ctx: ctx)
            return true
        case UNNotificationDefaultActionIdentifier:
            // The body tap: the app is foregrounding because the user chose
            // it, so nobody needs delivering anywhere afterward. `closedAt`
            // as `startedAt` keeps the tapped-through row timestamped to the
            // session end, exactly like an inline reply.
            //
            // Presented through `ScenePresenter` (device find, 2026-08-28):
            // a cover presented before the scene is active wedges, so the
            // presenter owns the whole dance — poll to `.active`, settle,
            // re-verify. Every outcome is recorded: presented, or abandoned
            // past the presenter's budgets (nothing is silently eaten, and
            // nothing is parked anywhere to leak).
            CloseReflectDiagnostics.recordTap("tap received")
            ScenePresenter.whenActive(onGiveUp: {
                CloseReflectDiagnostics.recordTap("tap abandoned, never active")
            }) {
                CloseReflectDiagnostics.recordTap("tap presented")
                ReflectionRouter.shared.begin(targetId: targetId, startedAt: closedAt,
                                              surface: Surface.closeIntent.rawValue)
            }
            return true
        default:
            return true                                 // dismissed; nothing to do
        }
    }

    /// The background write — a sibling of `QuickReflectionView`'s
    /// `logInterception` + `saveContent`, for the two paths that never stand
    /// the view up. One row, words included, `intercepted: true` (the
    /// notification WAS the reflection surface). A removed target drops the
    /// write silently — the response was still "ours", which is `handle`'s
    /// only contract.
    @MainActor
    private static func save(_ words: String, method: InputMethod,
                             targetId: UUID, at: Date, ctx: ModelContext) {
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == targetId })
        d.fetchLimit = 1
        guard let target = (try? ctx.fetch(d))?.first,
              target.isTracked else { return }          // removed since the post: drop it
        let reach = Reach(target: target, at: at,
                          surface: Surface.closeIntent.rawValue,
                          intercepted: true,
                          reflection: words.replacingOccurrences(
                              of: GuidedScript.appToken, with: target.displayName),
                          inputMethod: method.rawValue)
        ctx.insert(reach)
        try? ctx.save()
        Log.interception.notice("close reflection saved, \(method.rawValue, privacy: .public)")
    }
}
#endif
