import SwiftUI

/// The app's motion tokens (0069) — the time dimension 0060 left out. Views
/// name *meanings* only, exactly as they name semantic colours:
/// `Motion.response`, never `.snappy(duration: 0.22)`. Four indistinguishable
/// durations in the 0.2-0.28 band is what this file exists to end.
///
/// Curve follows meaning. `.snappy` is reserved for motion the user *caused*
/// with a tap this instant; `.smooth` (critically damped, no overshoot) carries
/// everything else. Duration scales with the size of the change: a press is
/// 0.12, a screen state is 0.3, data arriving is 0.45.
///
/// **Ruled out here on purpose**, so the list is read at the moment someone
/// reaches for one: `.bouncy` springs, looping or ambient motion, parallax,
/// animated splash screens, streak celebrations, confetti. Not austerity — the
/// app this wants to feel like is polished, not eager, and restraint is what
/// reads as confidence. See also 0005: no copy *or animation* reads as
/// judgmental. The looping exception lives in `OnboardingMotion`, which names
/// its own sanctioned callers: onboarding's illustrations, and (0078) the
/// connect guide's diagram dots.
enum Motion {
    /// Press states and focus. Below the threshold where it reads as animation.
    static let instant    = Animation.smooth(duration: 0.12)
    /// The app answering a tap: a value changing, a control swapping in place.
    static let response   = Animation.snappy(duration: 0.22)
    /// One state of a screen becoming another.
    static let transition = Animation.smooth(duration: 0.3)
    /// Data arriving. The slowest, because it is the one motion the user
    /// watches rather than causes.
    static let content    = Animation.smooth(duration: 0.45)
    /// Frame-rate tracking of a live signal. One caller: `RecordingWave`.
    static let live       = Animation.linear(duration: 0.06)

    /// How far a pressed control gives, and how much it dims. One number each,
    /// so the amount of "give" in the whole app is tunable from this line.
    static let pressScale: CGFloat  = 0.97
    static let pressOpacity: Double = 0.85

    /// Haptics, named for what happened rather than for the waveform.
    /// Deliberately NOT suppressed by Reduce Motion, which is a setting about
    /// visual movement, not about touch.
    enum Feedback {
        static let committed = SensoryFeedback.success
        static let picked    = SensoryFeedback.selection
        static let toggled   = SensoryFeedback.impact(weight: .light)
    }
}

/// SF Symbol effects are the platform's shared verb set — `.bounce` confirms,
/// `.replace` toggles a state, `.variableColor` shows a live signal, `.pulse`
/// shows something ongoing. Users read them identically in every Apple app,
/// which makes correct use free nativeness and incorrect use worse than none.
///
/// 0069 audited this app for every verb and sanctioned exactly **one site**:
///
/// - **`.replace`** needs one `Image` whose symbol name changes at runtime.
///   The mic disc is that glyph — `TapToSpeakMic` swaps `mic` for `stop` as a
///   recording opens, a genuine state toggle on a persisting image — and it is
///   the app's one use. Nothing else qualifies: the paused banner's `zzz` and
///   `play` are two separate always-present symbols, not a swap; the
///   unviewed-review dot appears and disappears rather than becoming another
///   symbol; and `TrackedSitesView`'s `doc.text`/`globe` is fixed when a site
///   is added and never editable afterwards.
/// - **`.bounce`** wants a glyph that persists through the moment it confirms.
///   The obvious candidate was the mic at record-start, and it was shipped for
///   exactly one review cycle before the review caught that it could not work
///   on that era's screen: the hero mic then unmounted the instant a recording
///   began, so the effect fired on a view being removed in the same update.
///   The mic persists through recording now, but the bounce stays out — the
///   replace transition and the disc's 1.04 scale already answer record-start,
///   and a third effect on the same state change is decoration.
/// - **`.pulse` and `.variableColor`** would both be decoration here: nothing
///   in this app is continuously live except the recording waveform, which is
///   already driven by the real mic level.
///
/// If a future screen gains a glyph that genuinely toggles state, or one that
/// survives the moment it confirms, these are the right answers for it. Do not
/// reach for one to make a screen livelier.
extension View {
    /// Implicit animation with the Reduce Motion policy folded in, so no call
    /// site can forget it. Nine hand-written `reduceMotion ? nil :` ternaries
    /// in one file, and three sites that missed entirely, is what this replaces.
    ///
    /// Attach at the LEAF that animates, never on a container: an implicit
    /// animation on a container propagates through the whole subtree at a cost
    /// proportional to its depth.
    ///
    /// The policy is *removal*, because in this app nearly every effect
    /// confirms something the copy already says. Where a → b would be genuinely
    /// ambiguous without motion, read `accessibilityReduceMotion` directly and
    /// substitute a cross-fade instead (0005's rule); the wrapped carousel is
    /// the one place that is load-bearing.
    func motion<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    let animation: Animation?
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

/// The press response every action in the app was missing.
///
/// `.buttonStyle(.plain)` was the right call in 0060 — it strips the accent
/// tint that would fight the token palette — but it strips the pressed state
/// too, and nothing replaced it. `PrimaryAction` filled a capsule with
/// `Tokens.textPrimary` and handed it to `.plain`, so pressing the app's
/// principal control changed nothing at all until the next screen arrived.
/// A control that does not acknowledge touch is a control people press twice.
///
/// Scale AND opacity: scale alone is invisible on a full-width capsule, and
/// opacity alone is invisible on a bare glyph.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // The environment is read in a nested View, not in the style itself:
        // a ButtonStyle is not a View, so @Environment on the style would be
        // read once and never updated.
        Pressable(configuration: configuration)
    }

    private struct Pressable: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion
                             ? Motion.pressScale : 1)
                .opacity(configuration.isPressed ? Motion.pressOpacity : 1)
                .animation(reduceMotion ? nil : Motion.instant,
                           value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    /// Drop-in for `.plain` across the app: the same flat rendering, plus a
    /// press.
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
