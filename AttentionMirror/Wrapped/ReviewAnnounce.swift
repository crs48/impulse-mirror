import Foundation
import UserNotifications
#if os(iOS)
import UIKit
#endif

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
/// they have not yet experienced. If they promote it, later ones arrive as
/// banners; if they turn it off, nothing here ever asks again.
///
/// ## Why local and not a push
///
/// The review is written on the device from data that never leaves it. A remote
/// push would need a device token and a timezone at the desk — a new per-install
/// identifier and a new way to reach the phone — to deliver a payload the device
/// already has. The only thing a server could add is a more reliable *wake*,
/// which is a separate question the soak is measuring (0056, option F2).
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

    @MainActor
    static func announce(_ stored: StoredReview,
                         center: UNUserNotificationCenter = .current()) async {
        #if os(iOS)
        // Already looking at the app? The home row's unviewed dot is right
        // there, and a banner over the screen you are holding is noise.
        guard UIApplication.shared.applicationState != .active else { return }

        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            // Lazily, at the first moment there is something worth announcing —
            // never at launch, where the ask would arrive before the feature has
            // shown its worth.
            guard (try? await center.requestAuthorization(options: [.alert, .provisional]))
                    == true else { return }
        case .denied:
            return                                  // asked and answered
        default:
            break
        }

        let content = UNMutableNotificationContent()
        content.title = "Your week is ready"
        content.body = stored.review.headline
        content.userInfo = [weekKey: stored.weekEnding]
        do {
            try await center.add(UNNotificationRequest(
                // Idempotent per week: a second announce for the same week
                // replaces rather than stacks.
                identifier: "review.\(stored.weekEnding)",
                content: content,
                trigger: nil))                      // nil = deliver now
            Log.review.notice("announced week \(stored.weekEnding, privacy: .public)")
        } catch {
            // Not worth failing a generation over — the review is already safe
            // on disk and the home row will show it regardless.
            Log.review.error("announce failed: \(String(describing: error), privacy: .public)")
        }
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
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let week = info[ReviewAnnounce.weekKey] as? String else { return }
        await MainActor.run {
            // Reads from disk, so the presentation is instant: there is no
            // network call anywhere on this path, which is the property that
            // makes tapping feel like opening a document rather than loading one.
            guard let stored = ReviewStore.shared.review(for: week) else { return }
            WrappedReviewRouter.shared.present(stored)
        }
    }
}
#endif
