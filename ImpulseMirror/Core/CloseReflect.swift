import Foundation
import Observation

/// The close-side brains of Reflect After Closing (0078), gathered in one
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

/// The close-question toggle (0078, coexist design): the intercept always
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

    /// The truth the intents and the gate read. Hard-false in Release AND on
    /// the Mac: the close side has no macOS delivery (no Is Closed automation,
    /// and `CloseReflectNotice` is iOS-only), so an after-mode Mac would
    /// silence every activation intercept with nothing on the far side of the
    /// session. A Release build must likewise behave exactly as shipped even
    /// if the UserDefaults key somehow holds true. The `-reflectAfterClosing`
    /// launch argument forces the mode on for previews and the test host
    /// without touching the persisted latch.
    nonisolated static var afterClosingEnabled: Bool {
        #if DEBUG && os(iOS)
        return UserDefaults.standard.bool(forKey: storageKey) || launchForced
        #else
        return false
        #endif
    }
}

// MARK: - Prototype diagnostics

/// Device-test observability (0078): the close automation fires in a
/// background intent with quiet delivery on the far end, so without this
/// there is no way to see whether it is wired at all — the open side's
/// "✓ working" has no close-side sibling. The intent records every fire and
/// what came of it; the Developer section's toggle caption reads it back.
/// DEBUG plumbing for the prototype, deliberately not `AutomationVerification`
/// (that latch feeds the shipping setup UI; this feeds a developer row).
enum CloseReflectDiagnostics {
    static let atKey = "closeReflect.lastFireAt"
    static let outcomeKey = "closeReflect.lastFireOutcome"

    static func record(_ outcome: String, at: Date = Date()) {
        UserDefaults.standard.set(at.timeIntervalSince1970, forKey: atKey)
        UserDefaults.standard.set(outcome, forKey: outcomeKey)
    }

    /// "never fired", or "posted, 2 minutes ago".
    static func describe(now: Date = Date()) -> String {
        let stored = UserDefaults.standard.double(forKey: atKey)
        guard stored > 0,
              let outcome = UserDefaults.standard.string(forKey: outcomeKey) else {
            return "never fired"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let when = formatter.localizedString(
            for: Date(timeIntervalSince1970: stored), relativeTo: now)
        return "\(outcome), \(when)"
    }
}

// MARK: - The phantom-close guard

/// Our own reflection UI taking the foreground backgrounds whatever app was
/// open, and iOS fires that app's Is Closed automation for it — a phantom
/// close, not a departure (0078). `ReflectionRouter` stamps this the moment
/// any reflection surface presents (every present path funnels through it),
/// and the close guard skips fires inside the window. The any-window is the
/// read: the backgrounded app is whichever one was foreground, and the
/// incomplete-setup screen knows no target at all.
///
/// This is what lets `minSession` be a product decision instead of a
/// correctness crutch: the original 45s existed partly to outlast this exact
/// dance.
enum InterceptPresentGuard {
    static let window: TimeInterval = 15

    private static let stamps = StampWindow(namespace: "interceptPresented", window: window)

    static func stamp(_ id: UUID, at: Date = Date()) { stamps.stamp(id, at: at) }
    static func stampAny(at: Date = Date()) { stamps.stampAny(at: at) }

    static func justPresented(now: Date = Date()) -> Bool {
        stamps.isWithin(nil, now: now)
    }

    /// Housekeeping for an untracked target (`Target.pruneResidue`).
    static func forget(_ id: UUID) { stamps.forget(id) }
    /// Test hygiene: the any-window would otherwise leak between tests.
    static func clearAny() { stamps.clearAny() }
}

// MARK: - The close-side cooldown

/// The close side's own re-ask window (0078). Its OWN `StampWindow` namespace:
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

    /// Housekeeping for an untracked target (`Target.pruneResidue`), same as
    /// the open side's: the key would otherwise sit in UserDefaults forever.
    static func forget(_ id: UUID) { stamps.forget(id) }
}

// MARK: - The guard

/// Decides whether a close fire earns the session question (0078).
///
/// Pure: every input is handed in, nothing is read from globals, so the
/// false-fire cases — our own intercept backgrounding the target, the stale
/// switcher close hours later — are plain unit tests
/// (`CloseReflectTests`). The intent gathers the state and acts on the
/// verdict; this only decides.
enum CloseReflectGuard {
    /// The shortest session worth asking about. Dropped from 45 to 5 seconds
    /// for the device-test phase (Ananta, 2026-08-28) so quick trial sessions
    /// trigger; note the original 45 was sized to eat the intercept's own
    /// false fire (escalation backgrounding the target), which cannot occur
    /// in after-mode where opens never present — revisit the number when the
    /// modes can coexist.
    static let minSession: TimeInterval = 5
    /// A sanity bound, not a freshness promise (0078 review). `elapsed` is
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
            case beforeMode, untracked, ownIntercept, tooShort, stale, cooldown
        }

        /// For `CloseReflectDiagnostics` — what the developer row shows.
        var brief: String {
            switch self {
            case .post:                 return "passed the guard"
            case .skip(.beforeMode):    return "skipped: mode off"
            case .skip(.untracked):     return "skipped: not tracked"
            case .skip(.ownIntercept):  return "skipped: our own screen closed it"
            case .skip(.tooShort):      return "skipped: session under \(Int(CloseReflectGuard.minSession))s"
            case .skip(.stale):         return "skipped: no recent session"
            case .skip(.cooldown):      return "skipped: just asked"
            }
        }
    }

    static func decide(
        afterModeOn: Bool,
        isTracked: Bool,
        interceptJustPresented: Bool, // InterceptPresentGuard — our UI covered the app
        latestCountedReachAt: Date?, // newest non-closeIntent Reach for the target
        openSideStamp: Date?,        // RetriggerGuard's per-app stamp
        closeCooldownClear: Bool,
        now: Date
    ) -> Verdict {
        guard afterModeOn else { return .skip(.beforeMode) }
        guard isTracked else { return .skip(.untracked) }
        // No pause check, deliberately (coexist design): pause silences the
        // intercept, and the close question is its own toggled experiment.
        guard !interceptJustPresented else { return .skip(.ownIntercept) }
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
