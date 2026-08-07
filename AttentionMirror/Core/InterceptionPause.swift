import Foundation

/// Global user-requested pause for interceptions (0035). While paused, the App
/// Intents and deep-link router still *count* fires (as silent "paused" Reaches,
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

    static func pause(until date: Date) { store.set(date.timeIntervalSince1970, forKey: untilKey) }
    static func resume() { store.removeObject(forKey: untilKey) }
}

/// The observable face of the pause for SwiftUI (0035), following the repo's
/// `TelemetryConsent` pattern. `InterceptionPause` stays a plain UserDefaults enum
/// because the background App Intents read it outside any view; this singleton is
/// the one source every pause-aware view watches, so the banner and rows update
/// without hand-wired refresh hooks (arming from anywhere updates the home
/// banner even though it was off-screen under the reflection cover).
@MainActor
@Observable
final class PauseState {
    static let shared = PauseState()

    /// The armed pause end, or nil once a timed pause has expired.
    private(set) var until: Date?

    /// Wakes this state up the moment a timed pause lapses. The *gate* needs no timer
    /// (it re-reads `InterceptionPause.until()` on every fire, so expiry is lazy and
    /// exact) but the *UI* caches `until`, and a cached value cannot expire on its own.
    /// Without this, a pause that ran out while the app sat in the foreground left the
    /// banner still claiming "Paused until 3:45 PM" long after reflections had resumed:
    /// the screen said one thing and the app did another.
    @ObservationIgnored private var expiry: Task<Void, Never>?

    private init() {
        until = InterceptionPause.until()
        scheduleExpiry()
    }

    func pause(until date: Date) {
        InterceptionPause.pause(until: date)
        until = date
        scheduleExpiry()
    }

    func pause(_ preset: PausePreset) { pause(until: preset.endDate()) }

    func resume() {
        InterceptionPause.resume()
        until = nil
        scheduleExpiry()
    }

    /// Re-read the store — for the paths a timer can't cover: the app was suspended
    /// across the expiry (timers don't run), or another process armed the pause.
    /// Called on scene activation.
    func refresh() {
        until = InterceptionPause.until()
        scheduleExpiry()
    }

    /// One pending wake-up at most. Indefinite pauses (`.distantFuture`) get none:
    /// there is nothing to wait for, and sleeping until the year 4001 is not a plan.
    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        guard let until, until != .distantFuture else { return }
        let seconds = until.timeIntervalSinceNow
        guard seconds > 0 else { self.until = nil; return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}

/// Human phrasing for a pause's end — shared by the chat confirmation, the home
/// banner, and Settings so the copy can't drift. No em dashes in user-facing copy.
enum PausePhrase {
    /// The one "what pausing does" sentence, shared by the home paused banner
    /// and the pause sheet so they can't drift apart. (It used to be in the
    /// Settings footer too; 0066's copy pass removed that footer, leaving the
    /// sheet as the second reader.) Both facts are load-bearing: no
    /// interruption, and honest counting (0035). Said in the app's own voice
    /// rather than the model's ("reaches are counted" was accurate and cold).
    static let stillCountedNote = "While paused, your apps open with no questions asked. Your mirror keeps counting quietly, so your patterns stay honest."

    static func describe(_ until: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if until == .distantFuture { return "until you unpause" }
        let time = until.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(until, inSameDayAs: now) { return "until \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(until, inSameDayAs: tomorrow) { return "until tomorrow at \(time)" }
        return "until \(until.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// The snooze menu's presets — the mute-style skeleton (0035): short, medium,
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
