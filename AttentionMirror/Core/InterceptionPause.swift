import Foundation

/// Global user-requested pause for interceptions (0035). While paused, the App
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

    /// Non-nil while a pause is armed; `.distantFuture` means "until I unpause".
    static func until(now: Date = Date()) -> Date? {
        let t = store.double(forKey: untilKey)
        guard t > 0 else { return nil }
        let date = Date(timeIntervalSince1970: t)
        return date > now ? date : nil
    }

    static func isPaused(now: Date = Date()) -> Bool { until(now: now) != nil }

    /// True for "until I unpause" (stored as `.distantFuture`, which round-trips
    /// exactly through its epoch seconds).
    static func isIndefinite(now: Date = Date()) -> Bool { until(now: now) == .distantFuture }

    static func pause(until date: Date) { store.set(date.timeIntervalSince1970, forKey: untilKey) }
    static func resume() { store.removeObject(forKey: untilKey) }
}

/// Human phrasing for a pause's end — shared by the chat confirmation, the home
/// banner, and Settings so the copy can't drift. No em dashes in user-facing copy.
enum PausePhrase {
    static func describe(_ until: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if until == .distantFuture { return "until you unpause" }
        let time = until.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(until, inSameDayAs: now) { return "until \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(until, inSameDayAs: tomorrow) { return "until tomorrow at \(time)" }
        return "until \(until.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// The snooze menu's presets — the group-chat mute skeleton (0035): short, medium,
/// natural boundary, indefinite. No free-form picker in v1.
enum PausePreset: CaseIterable {
    case debugTwoMinutes, oneHour, eightHours, untilTomorrow, untilUnpaused

    /// What the pause drawer offers. The 2-minute flavor is a DEBUG-only testing
    /// affordance (fast expiry loops on device via Xcode builds); Release builds
    /// (TestFlight, App Store) never show it.
    static var offered: [PausePreset] {
        #if DEBUG
        return allCases
        #else
        return [.oneHour, .eightHours, .untilTomorrow, .untilUnpaused]
        #endif
    }

    var label: String {
        switch self {
        case .debugTwoMinutes: return "DEBUG: 2 minutes"
        case .oneHour:         return "1 hour"
        case .eightHours:      return "8 hours"
        case .untilTomorrow:   return "Until tomorrow"
        case .untilUnpaused:   return "Until I unpause"
        }
    }

    /// "Until tomorrow" means the next 8:00 AM, whether armed at 9 PM or 1 AM.
    func endDate(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        switch self {
        case .debugTwoMinutes: return now.addingTimeInterval(2 * 60)
        case .oneHour:         return now.addingTimeInterval(60 * 60)
        case .eightHours:      return now.addingTimeInterval(8 * 60 * 60)
        case .untilTomorrow:   return calendar.nextDate(
                                   after: now, matching: DateComponents(hour: 8),
                                   matchingPolicy: .nextTime) ?? now.addingTimeInterval(16 * 3_600)
        case .untilUnpaused:   return .distantFuture
        }
    }
}
