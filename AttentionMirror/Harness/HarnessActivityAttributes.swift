#if os(iOS)
import Foundation
import ActivityKit

/// The Live Activity contract for a running harness (0029), shared by the app (which
/// starts/ends it) and the widget extension (which renders it). The countdown is
/// driven entirely by the static `armedAt…fireDate` window via `Text(timerInterval:)`,
/// so it animates client-side with **zero push updates** — "you can see the timer" is
/// literally true on the Lock Screen / Dynamic Island while you're inside the app.
struct HarnessActivityAttributes: ActivityAttributes {
    /// Live Activities require a content state; ours never changes (the fire date is
    /// fixed at arm time), so this is intentionally inert.
    public struct ContentState: Codable, Hashable {
        var placeholder: Int = 0
    }

    var sessionId: String   // so the app can find + end the right activity across launches
    var appName: String
    var armedAt: Date
    var fireDate: Date
}
#endif
