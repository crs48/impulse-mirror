import Foundation
#if os(iOS)
import ActivityKit
#endif

/// Starts and ends the harness Live Activity (0029). Best-effort throughout: if Live
/// Activities are disabled by the user, or no widget extension is present, every call
/// is a graceful no-op — the pull-out notification is the load-bearing mechanism, and
/// the countdown is a nicety on top. ActivityKit is iOS-only (0034): on macOS both
/// calls compile to the same graceful no-op.
enum HarnessLiveActivity {
    @MainActor
    static func start(for session: HarnessSession) {
        #if os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = HarnessActivityAttributes(
            sessionId: session.id.uuidString, appName: session.targetName,
            armedAt: session.armedAt, fireDate: session.fireDate)
        let content = ActivityContent(state: HarnessActivityAttributes.ContentState(),
                                      staleDate: session.fireDate.addingTimeInterval(60))
        // Throws (e.g. `.unsupportedTarget`) when no widget extension declares this
        // activity — swallow it; the feature still works via the notification.
        _ = try? Activity.request(attributes: attributes, content: content)
        #endif
    }

    /// End the activity for a session, matched by the id we baked into its attributes
    /// (so it works even after a relaunch dropped any in-memory handle).
    static func end(sessionId: UUID) {
        #if os(iOS)
        let key = sessionId.uuidString
        Task {
            for activity in Activity<HarnessActivityAttributes>.activities
            where activity.attributes.sessionId == key {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}
