import Foundation
import UserNotifications
#if os(iOS)
import UIKit
#endif

/// What `ReviewAnnounce` needs from the notification system.
///
/// A protocol rather than `UNUserNotificationCenter` directly because the centre
/// cannot be constructed or subclassed in a test, and the rules worth pinning
/// here are rules about *when we post*, not about UserNotifications: only for a
/// produced week, never for a failed one, never over an app the user is already
/// looking at, and once per backfill rather than four times.
protocol NotificationScheduling: Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    /// Returns whether provisional authorization was granted.
    func requestProvisional() async -> Bool
    func post(identifier: String, title: String, body: String, userInfo: [String: String]) async
    /// 0087 — a categoried post (the close question carries its reply
    /// action). Defaulted below so `ReviewAnnounce`'s call sites and the
    /// existing test doubles stay untouched; a double that asserts on
    /// categories implements this itself.
    func post(identifier: String, title: String, body: String,
              category: String, userInfo: [String: String]) async
}

extension NotificationScheduling {
    /// Legacy conformers drop the category — acceptable only because none of
    /// them posts a categoried notification.
    func post(identifier: String, title: String, body: String,
              category: String, userInfo: [String: String]) async {
        await post(identifier: identifier, title: title, body: body, userInfo: userInfo)
    }

    /// The ONE designed permission story (0054's condition for notifications
    /// returning): provisional, asked lazily at the first moment there is
    /// something worth delivering, never a prompt. Both posters — the weekly
    /// review's announce and the close question (0087) — go through this, so
    /// a change to the quiet-authorization rules changes them together.
    func ensureQuietAuthorization() async -> Bool {
        switch await authorizationStatus() {
        case .notDetermined:
            return await requestProvisional()
        case .denied:
            return false                        // asked and answered
        default:
            return true
        }
    }
}

/// The real one.
struct SystemNotificationCenter: NotificationScheduling {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func requestProvisional() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .provisional])) ?? false
    }

    func post(identifier: String, title: String, body: String,
              userInfo: [String: String]) async {
        await post(identifier: identifier, title: title, body: body,
                   category: "", userInfo: userInfo)
    }

    func post(identifier: String, title: String, body: String,
              category: String, userInfo: [String: String]) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = userInfo
        if !category.isEmpty { content.categoryIdentifier = category }
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: identifier, content: content,
                                      trigger: nil))          // nil = deliver now
        } catch {
            // Not worth failing a generation over — the review is already safe
            // on disk and the home row will show it regardless.
            Log.review.error("announce failed: \(String(describing: error), privacy: .public)")
        }
    }

}

/// "Your week is ready", posted from the generation that produced it (0056).
///
/// ## Why this is back, and on what terms
///
/// 0054 removed the notification layer for a stated reason — it had shipped
/// without a permission ask ever having been designed — and set an equally
/// stated condition for its return: *"if notifications ever return, they return
/// deliberately, with the permission ask designed in."* This is that design.
///
/// **There is no permission prompt.** Authorization is requested with
/// `.provisional`, which since iOS 12 delivers quietly to Notification Center
/// with Keep / Turn Off attached to the first notification itself. The user
/// decides after seeing one, rather than being asked to decide about a thing
/// they have not yet experienced.
///
/// ## Why local and not a push
///
/// The review is written on the device from data that never leaves it. A remote
/// push would need a device token and a timezone at the desk — a new per-install
/// identifier and a new way to reach the phone — to deliver a payload the device
/// already has. The only thing a server could add is a more reliable *wake*,
/// which is a separate question the soak is measuring.
///
/// ## When it fires
///
/// Exactly one place: the `.produced` path, after `ReviewStore.save` returned
/// and the outbox settled. "Fully processed" is literal — when this posts, the
/// review is on disk and openable with no network call on the tap path.
///
/// It does **not** fire for a failed week. A notification saying "we couldn't
/// write your week" is a push about our own bug, delivered to somebody who
/// cannot act on it; the home row and Diagnostics carry that, and Sentry carries
/// the urgency to us.
enum ReviewAnnounce {
    /// Key in `userInfo` carrying which week to open. Read by the delegate so a
    /// tap presents *that* week rather than `latest` — with 0042's history, an
    /// older week's notification opening the newest one is simply wrong.
    static let weekKey = "weekEnding"

    /// Whether the app is frontmost. Injectable for tests; on the Mac there is
    /// no notification path at all, so it is never consulted there.
    @MainActor
    static var isAppActive: () -> Bool = {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        true
        #endif
    }

    @MainActor
    static func announce(_ stored: StoredReview,
                         center: NotificationScheduling = SystemNotificationCenter()) async {
        #if os(iOS)
        // Already looking at the app? The home row's unviewed dot is right
        // there, and a banner over the screen you are holding is noise.
        guard !isAppActive() else { return }

        guard await center.ensureQuietAuthorization() else { return }

        await center.post(
            // Idempotent per week: a second announce for the same week replaces
            // rather than stacks.
            identifier: "review.\(stored.weekEnding)",
            title: "Your week is ready",
            body: stored.review.headline,
            userInfo: [weekKey: stored.weekEnding])
        Log.review.notice("announced week \(stored.weekEnding, privacy: .public)")
        #endif
    }
}

#if os(iOS)
/// Routes a tap on the ready notification to the week it names.
///
/// A delegate rather than a closure because `UNUserNotificationCenter` wants
/// one, and it must be installed before the app finishes launching or a tap that
/// cold-starts the app is dropped.
final class ReviewNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReviewNotificationDelegate()

    func install() {
        UNUserNotificationCenter.current().delegate = self
        // Categories, like the delegate, must exist before launch finishes
        // for a response that cold-starts the app to resolve. Registered in
        // ONE call: `setNotificationCategories` replaces the whole set, so
        // two callers would silently unregister each other.
        //
        // The set is rebuilt from scratch on every launch rather than added
        // to, which is also the fix for a stale category. Categories persist
        // on-device across installs, and the beta workflow flips one device
        // between Debug and Release builds: a leftover Debug-registered
        // CLOSE_REFLECT would otherwise keep a live reply field on old
        // questions that a Release delegate cannot handle, and a typed
        // reflection would fall through to the review route and vanish.
        var categories: Set<UNNotificationCategory> = []
        #if os(iOS)
        // 0090 — the question asked by notification, and the one category here
        // that ships.
        categories.insert(OpenReflectNotice.category())
        #endif
        #if DEBUG && os(iOS)
        categories.formUnion(CloseReflectNotice.categories())
        #endif
        UNUserNotificationCenter.current().setNotificationCategories(categories)
    }

    /// The COMPLETION-HANDLER delegate variants, deliberately (device find,
    /// 2026-08-28): the async variants are invoked by the runtime on a
    /// background thread, and `UNNotificationResponse` asserts main-thread
    /// access from there — an NSException ("Call must be made on main
    /// thread") in the middle of response handling. Because Shortcuts runs
    /// every automation intent inside this same process, that one exception
    /// then fails every open and close automation until the app is
    /// force-quit. The classic variants are called on the main thread.
    ///
    /// Completion timing is per-branch, and the split is load-bearing (0087
    /// review): the BACKGROUND inline reply wakes the process only until the
    /// completion runs, so its write happens BEFORE the completion or the
    /// system may suspend us mid-save and drop the reflection. A TAP that
    /// foregrounds the app is the opposite case — its presentation must NOT
    /// hold the completion (the activation handshake can wait on it), so it
    /// schedules and completes immediately.
    ///
    /// Foreground delivery (0087): without `willPresent`, a notification
    /// firing while the app's scene counts as foreground is silently
    /// discarded — no banner, not even Notification Center. The close
    /// question opts into presenting anyway (posted from a background intent
    /// that cannot know the scene state); the review announce keeps the
    /// suppressed default — it already guards `!isAppActive()` at the post,
    /// and a banner over the app you are holding is noise (0056).
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler:
                                    @escaping (UNNotificationPresentationOptions) -> Void) {
        #if DEBUG
        if notification.request.content.categoryIdentifier == CloseReflectNotice.categoryId {
            // No banner over a live reflection (0087 review): a banner
            // tapped mid-reflection replaces the screen, and a replacement
            // cannot rescue in-flight speech. List-only keeps the question
            // without offering the tap. Off-main the check HOPS and holds
            // the completion, like `didReceive` below (0087 review pass 4):
            // the old fallback assumed no reflection was up, failing open
            // to a tappable banner in exactly the unrescuable case.
            let respond: (Bool) -> Void = { up in
                completionHandler(up ? [.list] : [.banner, .list])
            }
            if Thread.isMainThread {
                respond(MainActor.assumeIsolated { ReflectionRouter.shared.pending != nil })
            } else {
                DispatchQueue.main.async {
                    respond(MainActor.assumeIsolated { ReflectionRouter.shared.pending != nil })
                }
            }
            return
        }
        #endif
        #if os(iOS)
        // 0090 — the open question, delivered while our own scene is
        // foreground. Without this it is silently discarded: no banner, not
        // even Notification Center. It is posted from a background intent
        // that cannot know the scene state, so it opts in — but never as a
        // tappable banner over a live reflection, for 0087's reason: a
        // banner tapped mid-reflection replaces the screen, and a
        // replacement cannot rescue in-flight speech.
        if notification.request.content.categoryIdentifier == OpenReflectNotice.categoryId {
            let respond: (Bool) -> Void = { up in
                completionHandler(up ? [.list] : [.banner, .list])
            }
            if Thread.isMainThread {
                respond(MainActor.assumeIsolated { ReflectionRouter.shared.pending != nil })
            } else {
                DispatchQueue.main.async {
                    respond(MainActor.assumeIsolated { ReflectionRouter.shared.pending != nil })
                }
            }
            return
        }
        #endif
        completionHandler([])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        #if os(iOS)
        // 0094: every notification we send lands here, and a tap on any of
        // them is what brought the person in. Marked before the branches, so
        // that a new kind of notification is covered too.
        let opensApp = !(response is UNTextInputNotificationResponse)
        if Thread.isMainThread {
            MainActor.assumeIsolated { Visit.shared.answeredNotification(opensApp: opensApp) }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { Visit.shared.answeredNotification(opensApp: opensApp) }
            }
        }
        // 0090 — the Minimal style's question. Same shape as the close
        // question below, and for the same reasons: the background reply's
        // write lands BEFORE the completion (the system holds the process
        // open only that long), the body tap only schedules, and the work
        // hops to main when the classic variant does not arrive there. A
        // Standard mirror's comes here too while its screen cools down (0094).
        if response.notification.request.content.categoryIdentifier
            == OpenReflectNotice.categoryId {
            let text = (response as? UNTextInputNotificationResponse)?.userText
            let action = response.actionIdentifier
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    _ = OpenReflectNotice.handle(actionIdentifier: action,
                                                 userText: text, userInfo: userInfo)
                }
                completionHandler()
            } else {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        _ = OpenReflectNotice.handle(actionIdentifier: action,
                                                     userText: text, userInfo: userInfo)
                    }
                    completionHandler()
                }
            }
            return
        }
        #endif
        #if DEBUG
        // 0087 — the close question. One delegate per center, so the session
        // question's responses arrive here and branch by category.
        if response.notification.request.content.categoryIdentifier
            == CloseReflectNotice.categoryId {
            let text = (response as? UNTextInputNotificationResponse)?.userText
            let action = response.actionIdentifier
            // The write for a background reply lands BEFORE the completion,
            // while the system is still holding the process open for us; the
            // body tap's branch inside `handle` only schedules (the
            // presenter fires later), so nothing here blocks activation.
            // Thread-branched rather than `assumeIsolated` alone (0087
            // review): the classic variants arrive on the main thread
            // empirically, not by documented contract, and a trap here would
            // poison the process every automation intent runs in. Off-main,
            // the work hops to main and the completion is held until it
            // lands — safe, because we are then not blocking the delivering
            // thread's actor.
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    _ = CloseReflectNotice.handle(actionIdentifier: action,
                                                  userText: text, userInfo: userInfo)
                }
                completionHandler()
            } else {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        _ = CloseReflectNotice.handle(actionIdentifier: action,
                                                      userText: text, userInfo: userInfo)
                    }
                    completionHandler()
                }
            }
            return
        }
        #endif
        // The review tap foregrounds the app, and presenting its cover before
        // the scene is active wedges the same way the close tap did (0087
        // review) — so it gets the same activation gate. On give-up it ROUTES
        // ANYWAY: the wrapped router's presentation is state-driven and can
        // safely wait for the next appearance, and a consumed "Your week is
        // ready" tap must never be lost (the pre-gate behavior).
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                ScenePresenter.whenActive(onGiveUp: { Self.route(userInfo) }) {
                    Self.route(userInfo)
                }
            }
        }
        completionHandler()
    }

    /// Factored out of the delegate plumbing so the routing rule — *that* week,
    /// not `latest` — is testable without a `UNNotificationResponse`, which
    /// cannot be constructed.
    @MainActor
    @discardableResult
    static func route(_ userInfo: [AnyHashable: Any],
                      store: ReviewStore = .shared,
                      router: WrappedReviewRouter = .shared) -> Bool {
        guard let week = userInfo[ReviewAnnounce.weekKey] as? String else { return false }
        // Reads from disk, so the presentation is instant: there is no network
        // call anywhere on this path, which is the property that makes tapping
        // feel like opening a document rather than loading one.
        guard let stored = store.review(for: week) else { return false }
        router.present(stored)
        return true
    }
}
#endif
