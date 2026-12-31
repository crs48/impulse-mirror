import Foundation
import Observation

/// The close-side brains of Reflect After Closing (0087), gathered in one
/// file: the prototype's mode latch, the close-side cooldown, and the pure
/// guard that decides whether a close fire earns the session question.
///
/// The *delivery* — the notification, its category, and the delegate handling
/// — lives in `CloseReflectNotice.swift`; the intent that calls all of this is
/// `ReflectAfterClosingIntent`. Everything here compiles in Release so the
/// vocabulary stays whole, but nothing here can *fire* in Release: the mode
/// read below is hard-false outside DEBUG, and the intent and notice are
/// `#if DEBUG` entirely.

// MARK: - The mode latch

/// The close-question toggle (0087, coexist design): the intercept always
/// behaves exactly as shipped, and this independently turns the after-close
/// question on. Deliberately UNAFFECTED by pause while the prototype runs
/// (Ananta, device test): pause silences the intercept; the close question
/// is its own experiment with its own switch. One value, device-local on
/// purpose (0065's rule considered: "is this device running the experiment"
/// is device state, the same reasoning as `proBeta.unlocked`).
///
/// Two reads, like `ProBeta`: the observable wraps the value for the Settings
/// toggle; the nonisolated static is what the background intents and the gate
/// read, because they run where no observable lives.
@MainActor
@Observable
final class ReflectionTiming {
    static let shared = ReflectionTiming()

    /// Pinned as a literal by `StoredValueTests` — renaming it silently
    /// flips every prototype device back to before-mode.
    static let storageKey = "reflectAfterClosing.enabled"

    var afterClosing: Bool {
        didSet { UserDefaults.standard.set(afterClosing, forKey: Self.storageKey) }
    }

    private init() {
        afterClosing = Self.afterClosingEnabled
    }

    /// The launch-argument override, read once — the argument list cannot
    /// change for the life of the process, and this is read on the intercept
    /// hot path.
    private nonisolated static let launchForced =
        ProcessInfo.processInfo.arguments.contains("-reflectAfterClosing")

    /// The truth the close intent reads. Hard-false in Release AND on the
    /// Mac: the close side has no macOS delivery (no Is Closed automation,
    /// and `CloseReflectNotice` is iOS-only), so the toggle there would
    /// promise a question that can never arrive. A Release build carries no
    /// close side even if the UserDefaults key somehow holds true. The
    /// `-reflectAfterClosing` launch argument forces the toggle on for
    /// previews and the test host without touching the persisted latch.
    /// (The intercept never reads this — the appendage rule.)
    nonisolated static var afterClosingEnabled: Bool {
        #if DEBUG && os(iOS)
        return UserDefaults.standard.bool(forKey: storageKey) || launchForced
        #else
        return false
        #endif
    }
}

// MARK: - Prototype diagnostics

/// Device-test observability (0087): the close automation fires in a
/// background intent with quiet delivery on the far end, so without this
/// there is no way to see whether it is wired at all — the open side's
/// "✓ working" has no close-side sibling. The intent records every fire and
/// what came of it; the Developer section's toggle caption reads it back.
/// DEBUG plumbing for the prototype, deliberately not `AutomationVerification`
/// (that latch feeds the shipping setup UI; this feeds a developer row).
enum CloseReflectDiagnostics {
    // TWO slots (0087 review): fire outcomes and tap lifecycle come from two
    // different subsystems, and one slot let a "tap presented" overwrite the
    // last automation-fire verdict — the developer row then misreported the
    // very question it exists to answer.
    static let atKey = "closeReflect.lastFireAt"
    static let outcomeKey = "closeReflect.lastFireOutcome"
    static let tapAtKey = "closeReflect.lastTapAt"
    static let tapOutcomeKey = "closeReflect.lastTapOutcome"

    static func record(_ outcome: String, at: Date = Date()) {
        UserDefaults.standard.set(at.timeIntervalSince1970, forKey: atKey)
        UserDefaults.standard.set(outcome, forKey: outcomeKey)
    }

    static func recordTap(_ outcome: String, at: Date = Date()) {
        UserDefaults.standard.set(at.timeIntervalSince1970, forKey: tapAtKey)
        UserDefaults.standard.set(outcome, forKey: tapOutcomeKey)
    }

    /// "never fired", or "posted, 2 minutes ago".
    static func describe(now: Date = Date()) -> String {
        line(atKey, outcomeKey, empty: "never fired", now: now)
    }

    /// Nil until a tap has ever happened, so the caption can omit the line.
    static func describeTap(now: Date = Date()) -> String? {
        UserDefaults.standard.double(forKey: tapAtKey) > 0
            ? line(tapAtKey, tapOutcomeKey, empty: "never", now: now) : nil
    }

    private static func line(_ atKey: String, _ outcomeKey: String,
                             empty: String, now: Date) -> String {
        let stored = UserDefaults.standard.double(forKey: atKey)
        guard stored > 0,
              let outcome = UserDefaults.standard.string(forKey: outcomeKey) else {
            return empty
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let when = formatter.localizedString(
            for: Date(timeIntervalSince1970: stored), relativeTo: now)
        return "\(outcome), \(when)"
    }
}

// MARK: - The close-side cooldown

/// The close side's own re-ask window (0087). Its OWN `StampWindow` namespace:
/// `"reflectCooldown"` belongs to the open side and means something else
/// (0044's resolution window), and crossing the two would let a close swallow
/// an open's echo handling or vice versa.
enum CloseRetriggerGuard {
    /// A debounce against the trigger double-firing for one close, nothing
    /// more — `minSession` is what spaces real questions out. It MUST stay
    /// below `CloseReflectGuard.minSession` (pinned by `CloseReflectTests`):
    /// at 60s it opened a dead zone where a reopen-and-legitimate-close inside
    /// the window cleared the old question (the open supersedes it) and then
    /// swallowed the new one as `.cooldown` — two sessions, zero questions.
    /// 3 while `minSession` runs at its device-test value of 5.
    static let window: TimeInterval = 3

    private static let stamps = StampWindow(namespace: "closeReflectCooldown", window: window)

    static func shouldAsk(_ id: UUID, now: Date = Date()) -> Bool {
        !stamps.isWithin(id, now: now)
    }

    static func stamp(_ id: UUID, at: Date = Date()) { stamps.stamp(id, at: at) }

    /// The settle-sleep guard (0087 review pass 4): the stamp window (3s) is
    /// deliberately SHORTER than the intent's 4s settle sleep, so a trigger
    /// double-fire landing 3-4s after the first outlived the cooldown and
    /// re-posted the same question, re-alerting the banner. Widening the
    /// window instead would reopen the dead zone the window comment above
    /// describes. So the in-between is guarded in memory: every automation
    /// fire runs inside this one process (Shortcuts runs intents in-app),
    /// and a process death mid-sleep never posts, so there is nothing to
    /// guard across processes.
    @MainActor private static var asking: Set<UUID> = []

    /// True if this fire may proceed; false while an earlier fire for the
    /// same target is still inside its settle sleep.
    @MainActor
    static func beginAsking(_ id: UUID) -> Bool {
        guard !asking.contains(id) else { return false }
        asking.insert(id)
        return true
    }

    @MainActor
    static func endAsking(_ id: UUID) { asking.remove(id) }

    /// Housekeeping for an untracked target (`Target.pruneResidue`), same as
    /// the open side's: the key would otherwise sit in UserDefaults forever.
    static func forget(_ id: UUID) { stamps.forget(id) }
}

// MARK: - The guard

/// Decides whether a close fire earns the session question (0087).
///
/// Pure: every input is handed in, nothing is read from globals, so the
/// false-fire cases — our own intercept backgrounding the target, the stale
/// switcher close hours later — are plain unit tests
/// (`CloseReflectTests`). The intent gathers the state and acts on the
/// verdict; this only decides.
enum CloseReflectGuard {
    /// The shortest session worth asking about. Dropped from 45 to 5 seconds
    /// for the device-test phase (Ananta, 2026-08-28) so quick trial sessions
    /// trigger. The intercept's phantom close (escalation backgrounds the
    /// target and fires Is Closed) is caught by `ownAppOpen` when it is
    /// delivered while our UI is still up — the common case. KNOWN RESIDUAL
    /// at this test value: a phantom QUEUED at escalation but delivered more
    /// than 5s after the "Open X" hand-off arrives with us backgrounded and
    /// is indistinguishable from a short real session, so it can post
    /// mid-session. The production 45s value closes that window entirely.
    static let minSession: TimeInterval = 5
    /// A sanity bound, not a freshness promise (0087 review). `elapsed` is
    /// measured from the session's START — the only timestamp the device has —
    /// so it cannot distinguish a six-hour session closed just now from a
    /// ten-minute one swiped out of the switcher six hours later. A tight cap
    /// therefore skipped exactly the marathon sessions most worth asking
    /// about. At a day, it only eats the absurd case (a multi-day switcher
    /// swipe), and a merely hours-late question costs little: it sits quietly
    /// in Notification Center and the next real session supersedes it.
    static let staleCap: TimeInterval = 24 * 3600

    enum Verdict: Equatable {
        case post(anchor: Date)
        case skip(Reason)

        enum Reason: Equatable {
            case beforeMode, untracked, ownAppOpen, tooShort, stale, cooldown
        }

        /// For `CloseReflectDiagnostics` — what the developer row shows.
        var brief: String {
            switch self {
            case .post:                 return "passed the guard"
            case .skip(.beforeMode):    return "skipped: mode off"
            case .skip(.untracked):     return "skipped: not tracked"
            case .skip(.ownAppOpen):    return "skipped: our screen was up"
            case .skip(.tooShort):      return "skipped: session under \(Int(CloseReflectGuard.minSession))s"
            case .skip(.stale):         return "skipped: no recent session"
            case .skip(.cooldown):      return "skipped: just asked"
            }
        }
    }

    static func decide(
        afterModeOn: Bool,
        isTracked: Bool,
        ownAppForeground: Bool,      // our UI up at fire time = the phantom close
        latestCountedReachAt: Date?, // newest non-closeIntent Reach for the target
        openSideStamp: Date?,        // RetriggerGuard's per-app stamp
        closeCooldownClear: Bool,
        now: Date
    ) -> Verdict {
        guard afterModeOn else { return .skip(.beforeMode) }
        guard isTracked else { return .skip(.untracked) }
        // Our own UI being frontmost at fire time means the close is one our
        // app caused (the intercept covering the target) or arrived while
        // the user is already in here; either way, no question. This covers
        // phantoms delivered pre-hand-off; see `minSession` for the residual
        // post-hand-off window at the 5s test value.
        guard !ownAppForeground else { return .skip(.ownAppOpen) }
        // No pause check, deliberately (appendage design): pause silences the
        // intercept, and the close question is its own toggled experiment.
        // And no "our own intercept" check: the phantom close our UI causes
        // (covering the target fires its Is Closed) is already caught by
        // `tooShort` — the open side stamps its cooldown at the exact moments
        // that cause it (escalation, hand-off, walking away from the
        // question), and that stamp is this guard's anchor.
        // The anchor is the last moment we know the user went in: the
        // admitting reach, or the later hand-off stamp (openTarget after a
        // long dwell on the reflection screen). Whichever is later is when
        // the session actually started.
        let anchor = [latestCountedReachAt, openSideStamp].compactMap { $0 }.max()
        guard let anchor else { return .skip(.stale) }
        let elapsed = now.timeIntervalSince(anchor)
        guard elapsed >= minSession else { return .skip(.tooShort) }
        guard elapsed <= staleCap else { return .skip(.stale) }
        guard closeCooldownClear else { return .skip(.cooldown) }
        return .post(anchor: anchor)
    }
}
