import Foundation

/// A mirror's style (0090): how loudly it asks. Standing policy, per app,
/// chosen when the mirror is made and editable forever after.
///
/// **Not a mode of the reflection screen.** `ReflectionMode` (0087) is which
/// face that screen wears once it is up; this decides whether it comes up at
/// all. The two names are one letter apart in meaning and must not be
/// confused.
///
/// **Pause outranks this, always** (`InterceptionGate`). A paused mirror is
/// silent whatever its style, and resuming restores the standing choice —
/// pause never writes a style, and a style never expires.
///
/// Raw values are storage and are pinned in `StoredValueTests`; display copy
/// lives in `label` and `blurb` and is free to move without touching a row.
/// They are deliberately behavioural (`screen` / `notification` / `count`)
/// rather than the names on the chips, because the names took three passes to
/// settle and the store must not follow copy around.
enum MirrorStyle: String, CaseIterable {
    /// The intercept: the reflection screen opens before the app does, as
    /// often as its `ScreenCooldown` allows (0094). What a nil `Target.style`
    /// reads as, so every mirror from before styles existed is still this one.
    case screen
    /// A push notification, posted by the same automation, answerable inline.
    /// The only style that depends on a system permission.
    case notification
    /// Counted, never asked. Not a pause: it does not expire.
    case count

    static let `default`: MirrorStyle = .screen

    /// The chip. Standard / Minimal / Silent reads as a scale, which is what a
    /// three-way choice is; the earlier sets ("Full reflection", "Quiet
    /// question") described three unrelated behaviours and left the reader to
    /// work out which was the most and which the least.
    var label: String {
        switch self {
        case .screen:       return "Standard"
        case .notification: return "Minimal"
        case .count:        return "Silent"
        }
    }

    /// The sentence under the preview. Says what happens, in the order it
    /// happens — not what the mirror "asks", which is the product's word for
    /// itself. The user's words are that a screen comes up, a push
    /// notification arrives, or nothing does.
    ///
    /// "Push notification" in full (Ananta, 2026-09-07): a bare "notification"
    /// could be anything the app sends, and this is the one that lands on the
    /// phone as the app opens.
    ///
    /// `opensApp` is false for a mirror the person named themself (0094). We
    /// have no address for those, so a screen that comes up first is one they
    /// have to find their own way back from, and the choice has to say so.
    func blurb(app: String, opensApp: Bool = true) -> String {
        switch self {
        case .screen where !opensApp:
            return "The reflection screen opens before \(app) does. "
                 + "We can't send you on to \(app) afterwards, so you'll go back to it yourself. "
                 + Self.howOften
        case .screen:
            return "The reflection screen opens before \(app) does. "
                 + "You can write something, or skip straight through. "
                 + Self.howOften
        case .notification:
            return "A push notification prompts you to reflect every time you open \(app). "
                 + "Swipe down to reflect in place."
        case .count:
            // The second clause is not padding: EVERY style needs the same
            // Shortcuts automation, because the automation is what counts.
            // Without this line, the Shortcuts setup walk immediately after
            // picking Silent reads as a mistake.
            return "No reflections. The shortcut still runs, so your mirror keeps "
                 + MirrorName.withFullStop("counting every time you open \(app)")
        }
    }

    /// True at every cooldown (0094), "every time" included, so the sentence
    /// never has to look one up.
    private static let howOften = "You choose how often the screen opens."

    /// What this mirror actually does on this device.
    ///
    /// Minimal without notification permission behaves as Silent, and that
    /// sentence was written in five places before this existed: the gate, the
    /// permission note, the styles list's mark, the mirror screen's line, and
    /// the picker's arrival check. One definition, so a screen cannot disagree
    /// with the gate about what a mirror is doing.
    ///
    /// The stored style is never rewritten to match — granting permission
    /// later restores the question with no user action — so this is a reading,
    /// not a state.
    func effective(notificationsAllowed: Bool) -> MirrorStyle {
        guard self == .notification, !notificationsAllowed else { return self }
        return .count
    }

    /// Set to something this device is not currently doing.
    func isMuted(notificationsAllowed: Bool) -> Bool {
        effective(notificationsAllowed: notificationsAllowed) != self
    }

    /// The permission sentence, when there is one to say.
    ///
    /// It belongs to Minimal (Ananta) rather than to a standing line of its
    /// own, and it is dropped once the device has said yes — on an allowed
    /// phone it is a warning about nothing. Because it appears only when
    /// Minimal is selected, **selecting must commit nothing**: see
    /// `StylePickerView`, where the button is what asks.
    ///
    /// Returned apart from the blurb rather than appended to it (Ananta,
    /// 2026-09-07) so the picker can set it on its own line. Four sentences
    /// running together made the one sentence that is about to cost the user
    /// a system prompt the easiest one to skim past.
    func permissionNote(notificationsAllowed: Bool) -> String? {
        guard isMuted(notificationsAllowed: notificationsAllowed) else { return nil }
        return "You'll need to allow push notifications."
    }
}
