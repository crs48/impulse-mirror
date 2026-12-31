import Foundation
import Observation

/// How often the reflection screen may open for one app (0094).
///
/// Every open of a Standard mirror used to raise it. With several apps set up
/// that was relentless, above all on the way back: open an app to send one
/// message, leave, return a minute later, be asked all over again. So once the
/// screen has opened for an app, that app's next opens get the quiet version
/// for a while (`InterceptionGate`): a push notification where this device
/// allows them, a counted open where it does not.
///
/// **Not what older code calls "cooldown".** `Reason.cooldown` and
/// `armsCooldown` are `RetriggerGuard`'s 20 seconds, which break the loop and
/// decide what one reach is. This only decides how loudly a reach that already
/// counts is asked about, and it never changes a number.
///
/// **Measured from the last time the screen opened, not from the last open of
/// the app.** Restarted by every open, it would never end for someone who is
/// in and out all day, and they are who the question is for.
///
/// Device-local in UserDefaults on purpose, like `RetriggerGuard` and
/// `TargetPause` (0065): the gate reads it in background and cold-launch runs,
/// and a screen that opened on the phone must not quiet the Mac. One key per
/// app per fact rather than a dictionary, so the intent writing a stamp and
/// the app writing a length can never undo each other.
enum ScreenCooldown {
    /// Stored as text because an integer key that was never set reads as 0,
    /// and here 0 is an answer someone can choose.
    enum Length: String, CaseIterable {
        case everyTime, fifteenMinutes, thirtyMinutes, oneHour, threeHours

        var seconds: TimeInterval {
            switch self {
            case .everyTime:      return 0
            case .fifteenMinutes: return 15 * 60
            case .thirtyMinutes:  return 30 * 60
            case .oneHour:        return 60 * 60
            case .threeHours:     return 3 * 60 * 60
            }
        }
    }

    /// What applies until somebody chooses. The only place it is written.
    static let defaultLength: Length = .oneHour

    private static let store = UserDefaults.standard

    /// Which mirrors this is about: the ones that raise the reflection screen.
    /// The Mac opens its panel for Minimal mirrors too (0090).
    static func applies(to style: MirrorStyle) -> Bool {
        #if os(macOS)
        return style != .count
        #else
        return style == .screen
        #endif
    }

    // MARK: How long

    static let lengthKey = "screenCooldown.length"
    private static func lengthKey(_ id: UUID) -> String { "\(lengthKey).\(id.uuidString)" }

    /// The length for every app that has none of its own.
    static var general: Length {
        get { read(lengthKey) ?? defaultLength }
        set { store.set(newValue.rawValue, forKey: lengthKey) }
    }

    /// This app's own length, or nil while it follows the general one.
    static func own(_ id: UUID) -> Length? { read(lengthKey(id)) }

    static func setOwn(_ length: Length?, for id: UUID) {
        if let length {
            store.set(length.rawValue, forKey: lengthKey(id))
        } else {
            store.removeObject(forKey: lengthKey(id))
        }
    }

    static func length(for id: UUID) -> Length { own(id) ?? general }

    /// An unknown word reads as "never chosen", the `Target.mirrorStyle` rule.
    private static func read(_ key: String) -> Length? {
        store.string(forKey: key).flatMap(Length.init(rawValue:))
    }

    // MARK: Whether

    /// `StampWindow` for its one hard-won rule: a stamp from the future means
    /// the clock moved, and is stale rather than recent.
    private static func openings(of id: UUID) -> StampWindow {
        StampWindow(namespace: "screenCooldown", window: length(for: id).seconds)
    }

    /// When the reflection screen is back for this app, or nil if it is not
    /// being held back. Worked out from today's length, so choosing another
    /// one takes effect on a cooldown that is already running.
    static func until(_ id: UUID, now: Date = Date()) -> Date? {
        let stamps = openings(of: id)
        guard stamps.isWithin(id, now: now), let last = stamps.last(id) else { return nil }
        return last.addingTimeInterval(stamps.window)
    }

    static func isCooling(_ id: UUID, now: Date = Date()) -> Bool {
        until(id, now: now) != nil
    }

    /// The reflection screen has REALLY opened over this app. Not for a
    /// notification posted or tapped, nor for a reflection started in here.
    static func stamp(_ id: UUID, at now: Date = Date()) {
        let wasTest = tests.isWithin(id, now: now)
        tests.forget(id)
        if !wasTest { openings(of: id).stamp(id, at: now) }
    }

    // MARK: The setup guide's test

    /// Ten minutes: iOS 17 to 25 ask before bringing us forward, and people
    /// put the phone down.
    private static let tests = StampWindow(namespace: "screenCooldown.test", window: 10 * 60)

    /// The setup guide is about to open this app to see whether the reflection
    /// screen comes up. It must come up, and it must not use up the first real
    /// question, so the stamp goes and the screen this test raises leaves none.
    ///
    /// A marker, because clearing the stamp when the test succeeds is too
    /// early: the guide hears of it the moment we come forward, and the intent
    /// stamps just after that.
    static func testWillStart(_ id: UUID, style: MirrorStyle, now: Date = Date()) {
        // An explicit retest is a new open even just after a reflection.
        RetriggerGuard.forget(id)
        guard style == .screen else {
            tests.forget(id)
            return
        }
        openings(of: id).forget(id)
        tests.stamp(id, at: now)
    }

    /// It raised none, so the next screen is a real one and has to count as one.
    static func testCameToNothing(_ id: UUID) {
        if tests.last(id) != nil { tests.forget(id) }
    }

    // MARK: Saying so, once

    static let quietAppKey = "screenCooldown.quietApp"
    static let explainedKey = "screenCooldown.explained"

    /// The app that last opened quietly because of this, until the home has
    /// explained it. Once per device, ever: whether this phone has shown its
    /// owner a card is a fact about the phone (0065).
    static var quietApp: UUID? {
        store.string(forKey: quietAppKey).flatMap(UUID.init(uuidString:))
    }

    static func noteQuietOpen(_ id: UUID) {
        guard !store.bool(forKey: explainedKey) else { return }
        store.set(id.uuidString, forKey: quietAppKey)
    }

    static func markExplained() {
        store.set(true, forKey: explainedKey)
        store.removeObject(forKey: quietAppKey)
    }

    /// Everything kept for an app that leaves the tracked set.
    static func forget(_ id: UUID) {
        openings(of: id).forget(id)
        tests.forget(id)
        setOwn(nil, for: id)
        if quietApp == id { store.removeObject(forKey: quietAppKey) }
    }
}

/// The observable face of the cooldown for SwiftUI (0094), after `PauseState`
/// and for its reasons: the gate needs the plain enum above, a screen needs
/// something that tells it when to redraw, and an end that is on screen has to
/// expire on its own. Every write is guarded on a real change (0067).
@MainActor
@Observable
final class ScreenCooldownState {
    static let shared = ScreenCooldownState()

    private(set) var general = ScreenCooldown.general
    private(set) var own: [UUID: ScreenCooldown.Length] = [:]
    /// When the reflection screen is back, for the apps being held back now.
    private(set) var ends: [UUID: Date] = [:]
    /// The app the home still owes an explanation about.
    private(set) var quietApp = ScreenCooldown.quietApp

    /// Every app a screen has asked about, re-read on each refresh.
    @ObservationIgnored private var known: Set<UUID> = []
    @ObservationIgnored private var expiry: Task<Void, Never>?

    private init() {}

    func length(for id: UUID) -> ScreenCooldown.Length { own[id] ?? general }
    func until(_ id: UUID) -> Date? { ends[id] }

    /// Whether an app held back sends a push notification. Never on the Mac,
    /// which posts none (0090) whatever its own system settings say.
    var notifies: Bool {
        #if os(macOS)
        return false
        #else
        return NotificationState.shared.allowed
        #endif
    }

    // MARK: Choosing

    /// Choosing a length also answers the home's card: whoever does it has
    /// found the page the card points to.
    func setGeneral(_ length: ScreenCooldown.Length) {
        ScreenCooldown.general = length
        markExplained()
    }

    /// Nil puts the app back on the general length.
    func setOwn(_ length: ScreenCooldown.Length?, for id: UUID) {
        ScreenCooldown.setOwn(length, for: id)
        known.insert(id)
        markExplained()
    }

    func markExplained() {
        ScreenCooldown.markExplained()
        refresh()
    }

    // MARK: Saying so

    /// The sentence for a mirror whose reflection screen is being held back,
    /// or nil while it is not.
    func note(for target: Target, screen: String = "the reflection screen") -> String? {
        guard raisesScreen(target), let end = until(target.id) else { return nil }
        return CooldownPhrase.quiet(until: end, app: target.displayName,
                                    notifies: notifies, screen: screen)
    }

    /// The mirror the home's one-time card is about, or nil for no card.
    func toExplain(among mirrors: [Target]) -> Target? {
        mirrors.first { $0.id == quietApp && raisesScreen($0) }
    }

    /// Whether this mirror raises the reflection screen, cooldown aside. Not
    /// while it is paused, alone or with the rest: the pause is why nothing
    /// appears then, and it has a mark of its own.
    private func raisesScreen(_ target: Target) -> Bool {
        ScreenCooldown.applies(to: target.mirrorStyle)
            && PauseState.shared.until == nil
            && PauseState.shared.pausedUntil(app: target.id) == nil
            // `PauseState` first hears of an app one frame after the home is up.
            && TargetPause.until(target.id) == nil
    }

    // MARK: What the seams report
    //
    // Published at once rather than at the next activation: a mirror can be
    // open underneath the reflection, and the Mac's window sits beside the app.

    func screenOpened(_ id: UUID) {
        ScreenCooldown.stamp(id)
        refresh(appIds: [id])
    }

    func openedQuietly(_ id: UUID) {
        ScreenCooldown.noteQuietOpen(id)
        refresh(appIds: [id])
    }

    /// The app has left the tracked set. Both copies, or an app added straight
    /// back brings its old card along. No actor, because `pruneResidue` has none.
    nonisolated static func forget(_ id: UUID) {
        ScreenCooldown.forget(id)
        if Thread.isMainThread {
            MainActor.assumeIsolated { shared.refresh() }
        } else {
            Task { @MainActor in shared.refresh() }
        }
    }

    // MARK: Keeping up

    /// Re-read the store. On appearing and on every activation, because the
    /// intent writes while no screen is up and timers stop while suspended.
    func refresh(appIds: [UUID] = []) {
        known.formUnion(appIds)
        var own: [UUID: ScreenCooldown.Length] = [:]
        var ends: [UUID: Date] = [:]
        for id in known {
            own[id] = ScreenCooldown.own(id)
            ends[id] = ScreenCooldown.until(id)
        }
        if general != ScreenCooldown.general { general = ScreenCooldown.general }
        if self.own != own { self.own = own }
        if self.ends != ends { self.ends = ends }
        if quietApp != ScreenCooldown.quietApp { quietApp = ScreenCooldown.quietApp }
        scheduleExpiry()
    }

    /// One wake at most, for the soonest end on record.
    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        guard let soonest = ends.values.min() else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, soonest.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}

/// Every sentence about the cooldown, in one place so they cannot drift (the
/// `PausePhrase` rule) and one test can read them all.
///
/// `notifies` is what an open in between does: true sends a push notification,
/// false only counts it. Each sentence says which, because an app that opens
/// with nothing in front of it looks like a mirror that has stopped working.
enum CooldownPhrase {
    static let title = "Cooldown"

    static func label(_ length: ScreenCooldown.Length) -> String {
        switch length {
        case .everyTime:      return "Every time"
        case .fifteenMinutes: return "15 minutes"
        case .thirtyMinutes:  return "30 minutes"
        case .oneHour:        return "1 hour"
        case .threeHours:     return "3 hours"
        }
    }

    // MARK: The page

    /// What the lengths mean, for one mirror or (nil) for all of them.
    static func about(app: String?, notifies: Bool) -> String {
        let waits = app.map { "After the reflection screen opens for \($0), it waits this long before it opens again." }
            ?? "After the reflection screen opens for an app, it waits this long before it opens for that app again."
        let between = notifies
            ? "a push notification asks instead, and your mirror still counts every open."
            : "\(app ?? "the app") just opens, and your mirror still counts it."
        return "\(waits) In between, \(between)"
    }

    /// The choice that hands one mirror back to the general length.
    static let sameAsOthers = "Same as other mirrors"

    /// The Mac raises its panel for Minimal mirrors too, so there the list is
    /// not only the Standard ones.
    static var listTitle: String {
        #if os(macOS)
        return "Your mirrors"
        #else
        return "Standard mirrors"
        #endif
    }
    static let listNote = "Choose a mirror to give it its own length. The rest use the one above."
    static let listEmpty = "None of your mirrors open the reflection screen right now."

    // MARK: Turning notifications on

    /// `asked` is whether iOS has spent its one prompt, after which only iOS
    /// Settings can turn them on.
    static func offer(asked: Bool) -> String {
        "Notifications are off, so nothing appears in between. Turn them on"
            + (asked ? " in Settings" : "") + " and a push notification will ask instead."
    }

    static func offerAction(asked: Bool) -> String {
        asked ? "Open Settings" : "Turn on notifications"
    }

    // MARK: While an app is being held back

    /// `screen` is "this screen" where the reader is looking at it.
    static func quiet(until: Date, app: String, notifies: Bool,
                      screen: String = "the reflection screen",
                      now: Date = Date(), calendar: Calendar = .current) -> String {
        // "until 3:45 PM", the pause's own phrase, made to open a sentence.
        let end = PausePhrase.describe(until, now: now, calendar: calendar)
        let instead = notifies ? "A push notification asks instead." : "Your mirror still counts it."
        return "\(end.prefix(1).uppercased())\(end.dropFirst()), \(app) opens without \(screen). \(instead)"
    }

    // MARK: The home's card

    static func cardTitle(app: String) -> String {
        "\(app) opened without the reflection screen"
    }

    /// The rule, not an account of one open, so it is still true once the
    /// reader has turned notifications on with the card up.
    static func cardBody(app: String, length: ScreenCooldown.Length, notifies: Bool) -> String {
        let often: String
        switch length {
        case .everyTime:      often = "every time"   // never shown: choosing it answers the card
        case .fifteenMinutes: often = "at most once every 15 minutes"
        case .thirtyMinutes:  often = "at most once every 30 minutes"
        case .oneHour:        often = "at most once an hour"
        case .threeHours:     often = "at most once every 3 hours"
        }
        let between = notifies
            ? "a push notification asks instead."
            : "\(app) just opens, and your mirror still counts it."
        return "The screen opens \(often) for \(app). In between, \(between)"
    }

    /// Follows it once iOS has spent its prompt. The button leads out of the
    /// app then, so the card says what for.
    static let cardSettings = "Turn on notifications in Settings and a push notification will ask instead."

    static func cardNotify(asked: Bool) -> String {
        asked ? "Open Settings" : "Notify me instead"
    }

    static let cardChange = "Change how often"
}
