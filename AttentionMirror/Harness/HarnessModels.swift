import Foundation
import SwiftData
import Observation

/// A **pull-out harness** (0029) — a self-set timer the user arms right before they
/// open a target app ("pull me out in 10 minutes"). When it fires, a calm, ignorable
/// notification invites them to come up for air. It is a rope they chose, never a
/// lockout: the open is not blocked and the notification is trivially dismissed.
///
/// Every session is first-class mirror data — being able to say "you set a 10-min
/// harness on Instagram 8× this week and came up for air 5 of them" is the whole
/// point. Ignoring a pull-out is data, not failure (mirrors the 0004 skip stance).
@Model
final class HarnessSession {
    @Attribute(.unique) var id: UUID
    var targetId: UUID
    var targetName: String
    var plannedSeconds: Int
    var armedAt: Date
    /// When the pull-out actually surfaced. We can't observe the fire while the app is
    /// backgrounded, so this is stamped on the user's first interaction, or by
    /// `reconcileExpired()` for a harness whose time passed with no response.
    var firedAt: Date?
    /// One of `HarnessOutcome`.
    var outcome: String
    var snoozeCount: Int

    init(targetId: UUID, targetName: String, plannedSeconds: Int) {
        self.id = UUID()
        self.targetId = targetId
        self.targetName = targetName
        self.plannedSeconds = plannedSeconds
        self.armedAt = Date()
        self.firedAt = nil
        self.outcome = HarnessOutcome.armed
        self.snoozeCount = 0
    }

    /// When this harness is scheduled to pull the user out.
    var fireDate: Date { armedAt.addingTimeInterval(TimeInterval(plannedSeconds)) }
}

/// The lifecycle states a harness can resolve into. Kept as strings so the SwiftData
/// column is migration-friendly (same pattern as `Attempt.outcome`).
enum HarnessOutcome {
    static let armed      = "armed"        // scheduled, not yet resolved
    static let wentBackIn = "wentBackIn"   // came up for air, chose to dive back in
    static let done       = "done"         // came up for air, stayed out
    static let snoozed    = "snoozed"      // asked for more time (a new harness is armed)
    static let ignored    = "ignored"      // the pull-out passed with no response
    static let cancelled  = "cancelled"    // disarmed before it fired

    /// Did the user surface at all (came up for air, either outcome)? Non-judgmental
    /// bucketing for the mirror — "let it pass" is not a failure, just a fact.
    static func surfaced(_ outcome: String) -> Bool {
        outcome == wentBackIn || outcome == done
    }
}

/// User-tunable harness preferences (0029). **Off by default** — turning it on is a
/// deliberate Settings action, keeping "the only intervention is the question" true
/// unless the user opts into a second, self-chosen one. Mirrors `CheckInSettings` /
/// `ProbeSettings`.
@MainActor
@Observable
final class HarnessSettings {
    static let shared = HarnessSettings()

    private let enabledKey = "harness.enabled"
    private let timeSensitiveKey = "harness.timeSensitive"
    private let quietKey = "harness.respectQuietHours"

    /// Master opt-in. When off, the "Open with a harness" affordance never appears.
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: enabledKey) } }
    /// Break through Focus / scheduled summary so a pull-out you *asked for* still
    /// lands. Uses `.timeSensitive` (no special Apple entitlement, unlike `.critical`).
    var timeSensitive: Bool { didSet { UserDefaults.standard.set(timeSensitive, forKey: timeSensitiveKey) } }
    /// A pull-out is user-requested, so by default it fires even during quiet hours
    /// (suppressing it would break the promise). Opt in to silence it overnight.
    var respectQuietHours: Bool { didSet { UserDefaults.standard.set(respectQuietHours, forKey: quietKey) } }

    /// The one-tap duration presets, in minutes.
    let presetsMinutes = [5, 10, 20]

    private init() {
        enabled = UserDefaults.standard.bool(forKey: enabledKey)
        timeSensitive = (UserDefaults.standard.object(forKey: timeSensitiveKey) as? Bool) ?? true
        respectQuietHours = UserDefaults.standard.bool(forKey: quietKey)
    }

    /// Remember the duration last used for an app so the common case is one tap.
    func lastMinutes(for id: UUID) -> Int? {
        let v = UserDefaults.standard.integer(forKey: "harness.last.\(id.uuidString)")
        return v == 0 ? nil : v
    }
    func rememberMinutes(_ minutes: Int, for id: UUID) {
        UserDefaults.standard.set(minutes, forKey: "harness.last.\(id.uuidString)")
    }
    /// The duration to preselect for an app: last-used, else the middle preset.
    func suggestedMinutes(for id: UUID) -> Int {
        lastMinutes(for: id) ?? presetsMinutes[min(1, presetsMinutes.count - 1)]
    }
}
