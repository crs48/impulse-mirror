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
/// produced report, never for a retry, and never over an app the user is
/// already looking at.
protocol NotificationScheduling: Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    /// Returns whether provisional authorization was granted.
    func requestProvisional() async -> Bool
    func post(identifier: String, title: String, body: String, userInfo: [String: String]) async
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
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = userInfo
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: identifier, content: content,
                                      trigger: nil))          // nil = deliver now
        } catch {
            // Not worth failing a generation over — the report is already safe
            // on disk and the home surface will show it regardless.
            Log.review.error("announce failed: \(String(describing: error), privacy: .public)")
        }
    }
}

/// "Your report is ready", posted from the wake that produced it.
///
/// Re-pointed at study reports by the 0080 swap; the rules are the weekly
/// review's (0056), unchanged, because they were never about cards:
///
/// **There is no permission prompt.** Authorization is requested with
/// `.provisional`, which delivers quietly to Notification Center with
/// Keep / Turn Off attached to the first notification itself — asked lazily,
/// at the first moment there is something worth announcing, never at launch.
///
/// **Local, not a push.** The report is written on the device from data that
/// never leaves it; a remote push would need a device token and a timezone at
/// the desk to deliver a payload the device already has.
///
/// **It fires in exactly one place**: `WeeklyReviewWake.run`, after
/// `StudyReviewFlow` returned a stored report — meaning the JSON is on disk,
/// the study is `reportReady`, and the tap path needs no network call. A
/// retry returns nil from the flow and announces nothing: a push about our
/// own failure is a push the reader cannot act on.
///
/// **The body names the study, never quotes it.** App name and date range
/// only — a lock screen is not a place for anyone's reflections.
enum ReviewAnnounce {
    /// Key in `userInfo` carrying which study's report to open (a UUID
    /// string). Read by the delegate so a tap presents *that* report.
    static let studyKey = "studyId"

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
    static func announce(_ stored: StoredStudyReport,
                         center: NotificationScheduling = SystemNotificationCenter()) async {
        #if os(iOS)
        // Already looking at the app? The home's own surface is right there,
        // and a banner over the screen you are holding is noise.
        guard !isAppActive() else { return }

        switch await center.authorizationStatus() {
        case .notDetermined:
            // Lazily, at the first moment there is something worth announcing —
            // never at launch, where the ask would arrive before the feature has
            // shown its worth.
            guard await center.requestProvisional() else { return }
        case .denied:
            return                                  // asked and answered
        default:
            break
        }

        let id = stored.studyId.uuidString.lowercased()
        await center.post(
            // Idempotent per study: a second announce for the same report
            // replaces rather than stacks.
            identifier: "report.\(id)",
            title: "Your report is ready",
            body: "\(stored.report.meta.appName), \(stored.report.meta.dateRange).",
            userInfo: [studyKey: id])
        Log.review.notice("announced report for study \(id, privacy: .public)")
        #endif
    }
}

#if os(iOS)
/// Routes a tap on the ready notification to the report it names.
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
        _ = await MainActor.run {
            Self.route(response.notification.request.content.userInfo)
        }
    }

    /// Factored out of the delegate plumbing so the routing rule — *that*
    /// report, not `latest` — is testable without a `UNNotificationResponse`,
    /// which cannot be constructed. A tap carrying a week key from a card-era
    /// notification (or a study id whose report is gone) routes nowhere.
    @MainActor
    @discardableResult
    static func route(_ userInfo: [AnyHashable: Any],
                      reports: StudyReportStore = .shared,
                      router: StudyReportRouter = .shared) -> Bool {
        guard let raw = userInfo[ReviewAnnounce.studyKey] as? String,
              let studyId = UUID(uuidString: raw) else { return false }
        // Reads from disk, so the presentation is instant: there is no network
        // call anywhere on this path, which is the property that makes tapping
        // feel like opening a document rather than loading one.
        guard let stored = reports.report(for: studyId) else { return false }
        router.present(stored)
        return true
    }
}
#endif
