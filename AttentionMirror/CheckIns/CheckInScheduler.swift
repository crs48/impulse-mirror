import Foundation
import UserNotifications
import Observation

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

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(60, s.cadenceMinutes * 60)), repeats: false
        )
        let request = UNNotificationRequest(identifier: "checkin-\(UUID().uuidString)",
                                            content: content, trigger: trigger)
        Task { try? await UNUserNotificationCenter.current().add(request) }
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
        if let itemId = info["itemId"] as? String {
            await MainActor.run { CheckInRouter.shared.present(itemId: itemId) }
        }
    }
}
