import Foundation
import UserNotifications
import SwiftData

/// Schedules the pull-out as a one-shot local notification (0029). This is a near
/// twin of `CheckInScheduler` — the notification stack already shipped in 0004, so
/// arming a harness is "schedule a one-shot, route the tap to a screen."
///
/// The timer counts **wall-clock minutes since you armed it**, not minutes of actual
/// use (true usage timing needs the deferred DeviceActivity entitlement, per 0004).
/// Honest for a self-set box; the copy says "~N minutes."
enum HarnessScheduler {
    static let categoryId = "harness.pullout"
    static let comeOutAction = "harness.comeOut"
    static let snoozeAction  = "harness.snooze"
    static let snoozeMinutes = 10
    /// The dialogue `module:` id (0029) a tree uses to offer a harness inline — the
    /// hook that finishes the old dead-end "A timer" branches (e.g. the YouTube tree).
    static let armModuleId = "harness.arm"

    private static func requestId(_ sessionId: UUID) -> String { "harness-\(sessionId.uuidString)" }

    // MARK: Authorization

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Register the actionable category once, at launch. `setNotificationCategories`
    /// replaces the app's set; check-ins register none, so owning this one is safe.
    static func registerCategory() {
        let comeOut = UNNotificationAction(
            identifier: comeOutAction, title: "Come out",
            options: [.foreground])
        let snooze = UNNotificationAction(
            identifier: snoozeAction, title: "+\(snoozeMinutes) more", options: [])
        let category = UNNotificationCategory(
            identifier: categoryId, actions: [comeOut, snooze],
            intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    // MARK: Arming

    /// Create + persist a session, remember the duration, schedule the pull-out, and
    /// (best-effort) start a visible Live Activity countdown.
    @MainActor
    static func arm(target: Target, minutes: Int) {
        let session = HarnessSession(targetId: target.id, targetName: target.displayName,
                                     plannedSeconds: effectiveSeconds(requested: minutes * 60))
        AppDatabase.shared.context.insert(session)
        try? AppDatabase.shared.context.save()
        HarnessSettings.shared.rememberMinutes(minutes, for: target.id)
        schedule(sessionId: session.id, name: target.displayName, seconds: session.plannedSeconds)
        HarnessLiveActivity.start(for: session)
    }

    /// Schedule (or reschedule) the one-shot for a session id.
    @MainActor
    static func schedule(sessionId: UUID, name: String, seconds: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Come up for air 🌊"
        content.body = "You set a harness on \(name). Jump back in later if you want."
        content.sound = .default
        content.categoryIdentifier = categoryId
        content.userInfo = ["harnessSessionId": sessionId.uuidString]
        if HarnessSettings.shared.timeSensitive {
            content.interruptionLevel = .timeSensitive   // break through Focus
        }
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(60, seconds)), repeats: false)
        let request = UNNotificationRequest(
            identifier: requestId(sessionId), content: content, trigger: trigger)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// Cancel a still-pending pull-out (used by disarm + before rescheduling a snooze).
    static func cancel(sessionId: UUID) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [requestId(sessionId)])
    }

    /// "+10 more" — resolve the current session as `snoozed` and arm a fresh one for
    /// the same app, carrying the snooze depth forward. Each session keeps exactly one
    /// terminal outcome, so an episode is a readable chain in the mirror.
    @MainActor
    static func snooze(sessionId: UUID, context: ModelContext? = nil) {
        let ctx = context ?? AppDatabase.shared.context
        var d = FetchDescriptor<HarnessSession>(predicate: #Predicate { $0.id == sessionId })
        d.fetchLimit = 1
        guard let old = try? ctx.fetch(d).first else { return }
        old.outcome = HarnessOutcome.snoozed
        old.firedAt = old.firedAt ?? Date()
        HarnessLiveActivity.end(sessionId: old.id)

        let next = HarnessSession(targetId: old.targetId, targetName: old.targetName,
                                  plannedSeconds: effectiveSeconds(requested: snoozeMinutes * 60))
        next.snoozeCount = old.snoozeCount + 1
        ctx.insert(next)
        try? ctx.save()
        schedule(sessionId: next.id, name: next.targetName, seconds: next.plannedSeconds)
        HarnessLiveActivity.start(for: next)
    }

    /// Honor the opt-in quiet-hours preference: if the user asked to be left alone
    /// overnight and it's quiet hours right now, extend the box so the pull-out lands
    /// at 8am instead of buzzing in the small hours. Never *shortens* the box.
    @MainActor
    static func effectiveSeconds(requested seconds: Int, now: Date = Date()) -> Int {
        guard HarnessSettings.shared.respectQuietHours, QuietHours.isNow else { return seconds }
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = 8; comps.minute = 0; comps.second = 0
        guard var eight = cal.date(from: comps) else { return seconds }
        if eight <= now { eight = cal.date(byAdding: .day, value: 1, to: eight) ?? eight }
        return max(seconds, Int(eight.timeIntervalSince(now)))
    }

    // MARK: Reconciliation

    /// On foreground, mark any harness that fired while we were away and was never
    /// acted on as `ignored` — data, not a nag. We can't run code at fire time while
    /// backgrounded, so this is where "let it pass" gets recorded.
    @MainActor
    static func reconcileExpired(now: Date = Date(), context: ModelContext? = nil) {
        let ctx = context ?? AppDatabase.shared.context
        let armed = HarnessOutcome.armed
        guard let sessions = try? ctx.fetch(FetchDescriptor<HarnessSession>(
            predicate: #Predicate { $0.outcome == armed })) else { return }
        var changed = false
        for s in sessions where s.fireDate <= now {
            s.outcome = HarnessOutcome.ignored
            s.firedAt = s.fireDate
            HarnessLiveActivity.end(sessionId: s.id)
            changed = true
        }
        if changed { try? ctx.save() }
    }
}
