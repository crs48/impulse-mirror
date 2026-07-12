import Foundation

/// Global user-requested pause for interceptions (0033). While paused, the App
/// Intents and deep-link router still *count* fires (as silent "paused" Attempts,
/// see `SilentOpen`) but never foreground — no interactable surface, nothing
/// visible on screen. That is the whole point: a screen share stays clean.
///
/// UserDefaults-backed for the same reason as `RetriggerGuard`: the intent reads
/// it in background/cold-launch runs, and the intent and app share one container.
/// Expiry is lazy — `until()` is a pure date comparison, so a timed pause needs
/// no timer or scheduled work to end.
enum InterceptionPause {
    private static let store = UserDefaults.standard
    private static let untilKey = "interceptionPause.until"

    /// Non-nil while a pause is armed; `.distantFuture` means "until I turn it off".
    static func until(now: Date = Date()) -> Date? {
        let t = store.double(forKey: untilKey)
        guard t > 0 else { return nil }
        let date = Date(timeIntervalSince1970: t)
        return date > now ? date : nil
    }

    static func isPaused(now: Date = Date()) -> Bool { until(now: now) != nil }

    /// True for "until I turn it off" (stored as `.distantFuture`, which round-trips
    /// exactly through its epoch seconds).
    static func isIndefinite(now: Date = Date()) -> Bool { until(now: now) == .distantFuture }

    static func pause(until date: Date) { store.set(date.timeIntervalSince1970, forKey: untilKey) }
    static func resume() { store.removeObject(forKey: untilKey) }
}

/// The snooze menu's presets — the group-chat mute skeleton (0033): short, medium,
/// natural boundary, indefinite. No free-form picker in v1.
enum PausePreset: CaseIterable {
    case thirtyMinutes, oneHour, untilTomorrow, untilTurnedOff

    var label: String {
        switch self {
        case .thirtyMinutes:  return "30 minutes"
        case .oneHour:        return "1 hour"
        case .untilTomorrow:  return "Until tomorrow"
        case .untilTurnedOff: return "Until I turn it off"
        }
    }

    /// "Until tomorrow" means the next 8:00 AM, whether armed at 9 PM or 1 AM.
    func endDate(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        switch self {
        case .thirtyMinutes:  return now.addingTimeInterval(30 * 60)
        case .oneHour:        return now.addingTimeInterval(60 * 60)
        case .untilTomorrow:  return calendar.nextDate(
                                  after: now, matching: DateComponents(hour: 8),
                                  matchingPolicy: .nextTime) ?? now.addingTimeInterval(16 * 3_600)
        case .untilTurnedOff: return .distantFuture
        }
    }
}
