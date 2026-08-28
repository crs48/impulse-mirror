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

/// The prototype's mode button (0078): before-mode is the shipped intercept,
/// after-mode moves the reflection to the far side of the session. One value,
/// device-local on purpose (0065's rule considered: "which reflection does
/// this device show" is device state, the same reasoning as `proBeta.unlocked`).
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

    /// The truth the intents and the gate read. Hard-false in Release: the
    /// whole close side is a DEBUG prototype, and a Release build must behave
    /// exactly as shipped even if the UserDefaults key somehow holds true.
    /// The `-reflectAfterClosing` launch argument forces the mode on for
    /// previews and the test host without touching the persisted latch.
    nonisolated static var afterClosingEnabled: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: storageKey)
            || ProcessInfo.processInfo.arguments.contains("-reflectAfterClosing")
        #else
        return false
        #endif
    }
}

// MARK: - The close-side cooldown

/// The close side's own re-ask window (0078). Its OWN `StampWindow` namespace:
/// `"reflectCooldown"` belongs to the open side and means something else
/// (0044's resolution window), and crossing the two would let a close swallow
/// an open's echo handling or vice versa.
enum CloseRetriggerGuard {
    /// Longer than the open side's 20s: this gates a *question*, not a loop
    /// breaker, and bouncing out of an app twice in a minute is one session's
    /// worth of asking.
    static let window: TimeInterval = 60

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
    /// The shortest session worth asking about — and, load-bearing rather
    /// than polite: our own intercept escalating backgrounds the target and
    /// fires Is Closed seconds into every intercepted session. This must
    /// comfortably exceed that dance, measured from the anchor.
    static let minSession: TimeInterval = 45
    /// A close fire can arrive hours after the session actually ended (the
    /// app switcher's late swipe-up). Past this, the question would be about
    /// a time the user no longer remembers as "just now".
    static let staleCap: TimeInterval = 6 * 3600

    enum Verdict: Equatable {
        case post(anchor: Date)
        case skip(Reason)

        enum Reason: Equatable {
            case beforeMode, untracked, paused, tooShort, stale, cooldown
        }
    }

    static func decide(
        afterModeOn: Bool,
        isTracked: Bool,
        isPaused: Bool,
        latestCountedReachAt: Date?, // newest non-closeIntent Reach for the target
        openSideStamp: Date?,        // RetriggerGuard's per-app stamp
        closeCooldownClear: Bool,
        now: Date
    ) -> Verdict {
        guard afterModeOn else { return .skip(.beforeMode) }
        guard isTracked else { return .skip(.untracked) }
        guard !isPaused else { return .skip(.paused) }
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
