import Foundation
import UserNotifications
import Observation
import SwiftData

/// Schedules mid-session check-ins as local notifications (0004). The check-in
/// surfaces as an ignorable banner that, when tapped, opens the tap-based check-in
/// — matching the "get out of your way" philosophy. (True usage-threshold timing
/// via DeviceActivity is deferred — entitlement.)
enum CheckInScheduler {
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Schedule the next check-in `cadence` minutes from now (event-contingent:
    /// called when a target is opened). Respects enabled/paused/quiet-hours.
    @MainActor
    static func scheduleNext() {
        let s = CheckInSettings.shared
        guard s.enabled, !s.paused, !QuietHours.isNow else { return }
        let candidates = CheckInCatalog.all.filter { s.optedPackIds.contains($0.id) }.flatMap(\.items)
        guard let item = candidates.randomElement() else { return }

        let content = UNMutableNotificationContent()
        content.title = "Quick check-in 👋"
        content.body = item.prompt
        content.userInfo = ["itemId": item.id, "packId": item.packId]

        // Adaptive backoff (0004): if the user skips most check-ins, space them out.
        let multiplier = recentSkipRate() > 0.7 ? 2 : 1
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(60, s.cadenceMinutes * 60 * multiplier)), repeats: false
        )
        let request = UNNotificationRequest(identifier: "checkin-\(UUID().uuidString)",
                                            content: content, trigger: trigger)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// Skip+ignore fraction over the most recent check-ins.
    @MainActor
    private static func recentSkipRate() -> Double {
        var d = FetchDescriptor<CheckInResponse>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        d.fetchLimit = 12
        let recent = (try? AppDatabase.shared.context.fetch(d)) ?? []
        guard !recent.isEmpty else { return 0 }
        let skipped = recent.filter { $0.status != "answered" }.count
        return Double(skipped) / Double(recent.count)
    }
}

/// Routes a tapped check-in notification into the check-in UI.
@MainActor
@Observable
final class CheckInRouter {
    static let shared = CheckInRouter()
    private init() {}

    var pending: PendingCheckIn?

    func present(itemId: String) {
        guard let item = CheckInCatalog.item(id: itemId) else { return }
        pending = PendingCheckIn(item: item)
    }
    func clear() { pending = nil }
}

struct PendingCheckIn: Identifiable, Equatable {
    let id = UUID()
    let item: CheckInItem
}

/// Foreground presentation + tap routing.
final class CheckInNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CheckInNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        // 0029 — a pull-out harness notification: snooze silently, or present decompress.
        if let sid = info["harnessSessionId"] as? String, let id = UUID(uuidString: sid) {
            switch response.actionIdentifier {
            case HarnessScheduler.snoozeAction:
                await MainActor.run { HarnessRouter.shared.snooze(sessionId: id) }
            default:   // default tap or the "Come out" action
                await MainActor.run { HarnessRouter.shared.present(sessionId: id) }
            }
            return
        }
        // 0045 — the "your week is ready" notification. An announced review
        // (0049) names its week and is already on disk, so the tap is a
        // presentation with no await in it; the backstop names no week, so
        // generation still happens here and `present(weekEnding:)` falls back
        // to the newest stored review.
        if info["weeklyReview"] != nil {
            let weekEnding = info["weekEnding"] as? String
            await Task { @MainActor in
                if weekEnding == nil || ReviewStore.shared.review(for: weekEnding!) == nil {
                    await WeeklyReviewCoordinator.generateIfDue(ctx: AppDatabase.shared.context)
                }
                WrappedReviewRouter.shared.present(weekEnding: weekEnding)
            }.value
            return
        }
        if let itemId = info["itemId"] as? String {
            await MainActor.run { CheckInRouter.shared.present(itemId: itemId) }
        }
    }
}
