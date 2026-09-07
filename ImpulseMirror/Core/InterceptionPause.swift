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

/// The same pause, scoped to one app (0064). The global pause (the home
/// toolbar's `zzz`) silences every mirror;
/// this silences one — for the road trip where Maps' prompt is noise but
/// Instagram's is not, the work app that is compulsory 9-5, and the new app you
/// want counted before you are ready to be asked about it.
///
/// **Pause is not a pause in tracking. It is a silencing of the interception
/// interface** (Ananta, 0064). A per-app-paused fire records the same silent
/// reach (`intercepted == false`) as a globally-paused one, and — like the
/// global rule — arms no cooldown window, so a run of opens while paused
/// records a reach each.
///
/// Deliberately `UserDefaults` and not a `Target` field: the gate reads this in
/// background/cold-launch intent runs (a SwiftData fetch in that path is what
/// 0035 declined), it needs no schema version, and pause state *should* die
/// with the device — "paused until last Tuesday" restored from an old backup is
/// garbage. Keyed like `StampWindow`'s per-app stamps, and pruned by the same
/// hook (`Target.pruneResidue`) when an app leaves the tracked set.
enum TargetPause {
    private static let store = UserDefaults.standard
    private static func key(_ id: UUID) -> String { "interceptionPause.app.\(id.uuidString)" }

    /// Non-nil while this app is paused; `.distantFuture` means "until I unpause".
    /// Lazy expiry, exactly as the global pause: a pure date comparison.
    static func until(_ id: UUID, now: Date = Date()) -> Date? {
        let t = store.double(forKey: key(id))
        guard t > 0 else { return nil }
        let date = Date(timeIntervalSince1970: t)
        return date > now ? date : nil
    }

    static func isPaused(_ id: UUID, now: Date = Date()) -> Bool { until(id, now: now) != nil }

    static func pause(_ id: UUID, until date: Date) {
        store.set(date.timeIntervalSince1970, forKey: key(id))
    }

    static func resume(_ id: UUID) { store.removeObject(forKey: key(id)) }

    /// Housekeeping for a target leaving the tracked set — the same call as
    /// `resume`, named for what the call site means. Clearing on untrack is also
    /// the right behaviour: a re-tracked app must not resurrect a stale pause.
    static func forget(_ id: UUID) { resume(id) }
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

    /// The armed global pause end, or nil once a timed pause has expired.
    private(set) var until: Date?

    /// Per-app pause ends (0064), for the apps this state has been told about.
    /// Seeded and re-read by `refresh(appIds:)` — the home screen already holds
    /// the tracked list, so passing it in keeps this out of `TargetStore` and
    /// keeps the "arm anywhere, update everywhere" property the banner relies on.
    private(set) var appUntil: [UUID: Date] = [:]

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

    /// Clears the GLOBAL pause only. Per-app pauses stand through it (0064):
    /// they were armed for app-specific reasons this button knows nothing about,
    /// and the row that keeps its mark under the banner is what makes that
    /// unsurprising.
    func resume() {
        InterceptionPause.resume()
        until = nil
        scheduleExpiry()
    }

    // MARK: Per-app (0064)

    /// This app's pause end, or nil. Named apart from the `until` property so a
    /// call site can never be read as the global one.
    func pausedUntil(app id: UUID) -> Date? { appUntil[id] }

    func pause(app id: UUID, until date: Date) {
        TargetPause.pause(id, until: date)
        appUntil[id] = date
        scheduleExpiry()
    }

    func pause(app id: UUID, _ preset: PausePreset) { pause(app: id, until: preset.endDate()) }

    func resume(app id: UUID) {
        TargetPause.resume(id)
        appUntil[id] = nil
        scheduleExpiry()
    }

    /// Re-read the store — for the paths a timer can't cover: the app was suspended
    /// across the expiry (timers don't run), or another process armed the pause.
    /// Called on scene activation. Pass the tracked ids so pauses armed in an
    /// earlier launch are picked up; the ids already known are always re-read.
    /// Every write here is guarded on an actual change (0067). `@Observable`
    /// publishes on assignment, not on difference, and this runs from `.task`
    /// on two screens — so an unconditional `until = …` / `appUntil = …`
    /// re-rendered every pause-aware view one frame after it appeared, even
    /// when nothing had moved. On iOS 26 that re-formed the toolbar's Liquid
    /// Glass group, which read as a shadow flashing under the buttons on load.
    func refresh(appIds: [UUID] = []) {
        let global = InterceptionPause.until()
        if until != global { until = global }
        var live: [UUID: Date] = [:]
        for id in Set(appUntil.keys).union(appIds) {
            if let end = TargetPause.until(id) {
                live[id] = end
            } else {
                // Lazy expiry leaves the key behind — it reads as unpaused but
                // sits in the store until the app is untracked. Drop it here,
                // the one place already walking the ids on a cold path.
                TargetPause.forget(id)
            }
        }
        if appUntil != live { appUntil = live }
        scheduleExpiry()
    }

    /// One pending wake-up at most, for the soonest end among the global pause and
    /// every known app pause. Indefinite pauses (`.distantFuture`) get none: there
    /// is nothing to wait for, and sleeping until the year 4001 is not a plan.
    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil

        // A cached end that has already passed must not outlive it — the screen
        // would say one thing while the gate did another.
        let now = Date()
        if let until, until <= now { self.until = nil }
        // Same rule as `refresh`: assigning the filter result unconditionally
        // published a change on every call, and this one runs from `init`,
        // every arm, every resume and every expiry wake.
        let live = appUntil.filter { $0.value > now }
        if appUntil != live { appUntil = live }

        let ends = ([until].compactMap { $0 } + Array(appUntil.values))
            .filter { $0 != .distantFuture }
        guard let soonest = ends.min() else { return }
        let seconds = soonest.timeIntervalSince(now)
        guard seconds > 0 else { return }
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
    ///
    /// Scoped, but never reworded (0067, Ananta). It was one scope-agnostic
    /// string until a per-app drawer titled "Pause Reddit Reflections" went on
    /// explaining what happens to "your apps" — the general sentence under the
    /// specific heading read as boilerplate. Both variants say the same two
    /// facts in the same order and differ only in their subject, which is the
    /// point: the promise cannot drift, because there is still exactly one
    /// place it is written.
    ///
    /// "prompting for reflection" names what actually stops: bare "asking" left
    /// the reader to guess what was being asked. The old sentence closed on "so
    /// your patterns stay honest" — a clause explaining why to feel good about
    /// the promise, which is not how anyone talks. State the two facts and stop.
    static func stillCountedNote(app: String? = nil) -> String {
        guard let app else {
            return "While paused, apps open without prompting for reflection. Your mirror still counts them."
        }
        return "While paused, \(app) opens without prompting for reflection. Your mirror still counts it."
    }

    /// The pause drawer's title. "Reflections", not "Impulse Mirror": pausing
    /// stops the question, never the counting.
    ///
    /// Both scopes name it (0067, Ananta). "Pause Reddit" read as pausing the
    /// app — which this cannot do, and which is the one misunderstanding the
    /// drawer must not invite; "Pause Reddit Reflections" says what stops and
    /// keeps the two titles parallel.
    /// 0088 — "All", to match the entry points that open it and its per-app
    /// sibling, which has always named its scope. With three styles in play a
    /// user needs to know instantly whether a control is about this mirror or
    /// every mirror.
    static let globalSheetTitle = "Pause All Reflections"
    static func appSheetTitle(_ app: String) -> String { "Pause \(app) Reflections" }

    /// The one place scope becomes copy: pass the app, or nil for everything.
    static func sheetTitle(app: String?) -> String {
        app.map(appSheetTitle) ?? globalSheetTitle
    }

    /// The row's context-menu item. The ellipsis is the iOS convention for "this
    /// opens something that asks more".
    static func pauseAppMenuItem(_ app: String) -> String { "Pause \(app)…" }

    /// What a paused row says in place of its count. It used to carry the count
    /// too ("Paused · 3 today") so the still-counting promise was visible on the
    /// row itself; 0067 cut it back to the one word (Ananta) because "Paused",
    /// a count and a zzz glyph made a paused row the loudest thing on a screen
    /// whose whole point is quiet. The promise still has two homes the user can
    /// reach: the pause sheet and the paused banner.
    static let pausedRowDetail = "Paused"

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
