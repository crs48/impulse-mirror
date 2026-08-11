import SwiftUI

/// The intercept's microphone, in two grammars (0068).
///
/// **Tap**: hands off. The disc becomes a stop button and ends the session
/// when pressed again. **Hold**: record while pressed, release to keep the
/// words. There is no cancel in either — nothing is sent anywhere, the words
/// land in a field you can edit, and the one gesture that could destroy them
/// was the only irreversible thing here (0068).
///
/// Both are the SAME recording. The recorder starts on touch down and the mode
/// is decided at release, so a hold that was too quick becomes a tap with its
/// audio intact and nobody's first three words are lost to a gesture
/// threshold. That is also why the screen never teaches the gesture: whichever
/// thing the thumb does is a thing that works, so there is nothing to warn
/// anyone about in advance.
///
/// It is deliberately NOT a `Button`: a button's press handling and a
/// `DragGesture` fight over the same touch. The button traits are declared
/// explicitly instead, and VoiceOver activation runs `onTap` — the tap path,
/// which is fully accessible, because a custom drag gesture is invisible to
/// VoiceOver and hold must never be the only way to do anything.
struct HoldToSpeakMic: View {
    var diameter: CGFloat = 104
    var glyphSize: CGFloat = 32
    /// Which of the three states the control is in. It used to be a lone
    /// `isHolding` flag, which could not describe the hands-free session — and
    /// the hands-free session now lives on this button too, rather than being
    /// handed off to a separate pair of discs.
    enum Phase { case idle, holding, handsFree }
    var phase: Phase = .idle
    /// Held, but the microphone is not open yet. Opening it is slow enough to
    /// see, so the screen says so rather than implying it is already listening.
    var isWarming: Bool = false
    /// What the disc shows while a finger is on it: a filled mic on the hero, a
    /// send arrow in the compose bar, where the disc is the thing the words are
    /// travelling towards.
    var heldGlyph: String = "mic.fill"

    var onPressBegan: () -> Void = {}
    var onPressEnded: (_ elapsed: TimeInterval) -> Void = { _ in }
    /// VoiceOver activation, and any other synthesized press.
    var onTap: () -> Void = {}

    private var isActive: Bool { phase != .idle }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressStart: Date?

    /// Under this, a press is a tap and the recording continues hands free.
    ///
    /// 0.5s is the platform's own touch-and-hold: `UILongPressGestureRecognizer`
    /// defaults `minimumPressDuration` to exactly this, so it is the number a
    /// thumb has already been trained on by every context menu in iOS. It is
    /// also the right side of an asymmetry. Too low and a deliberate tap reads
    /// as a hold: we stop, transcribe roughly nothing, and the screen appears
    /// to do nothing at all. Too high and a brisk hold reads as a tap: the
    /// recording simply keeps running and the disc becomes a stop button. One
    /// extra press, nothing lost.
    static let tapThreshold: TimeInterval = 0.5

    var body: some View {
        disc
            .contentShape(Circle())
            .gesture(press)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Record your reason")
            // No hint. A hint here would have to describe the hold, and
            // VoiceOver cannot perform it — telling someone to touch and hold
            // when activating gives them the hands-free recorder instead is
            // worse than saying nothing. Activating it starts a hands-free
            // session and turns this same button into a labelled stop, which
            // is the whole story for that path.
            .accessibilityAction { onTap() }
            // A gesture can end without `onEnded` (a system takeover, a call).
            // The parent moving out of `.holding` is the signal to forget the
            // press, so the next one is not swallowed as a continuation.
            .onChange(of: phase) { _, new in
                if new != .holding { pressStart = nil }
            }
    }

    private var disc: some View {
        Image(systemName: glyph)
            // The mic becoming a stop button is the clearest moment in the
            // hands-free flow, so it gets a real transition rather than a swap.
            .contentTransition(.symbolEffect(.replace))
            // Pinned: the hero glyph inside a fixed disc (0060 sanctions the
            // mic as one of the few places a point size survives).
            .font(.system(size: glyphPointSize, weight: .regular))
            .foregroundStyle(Tokens.onChip)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(Tokens.chip))
            .scaleEffect(isActive && !reduceMotion ? 1.04 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: phase)
    }

    /// Idle is a mic. Holding is whatever the caller asked for — a filled mic
    /// on the hero, a send arrow in the compose bar. Hands free is a stop
    /// button, because the same disc is now what ends that session.
    private var glyph: String {
        switch phase {
        case .idle:      return "mic"
        case .holding:   return heldGlyph
        // Outline, not `stop.fill`. A solid square carries far more ink than a
        // mic outline does, and next to it the filled version read as a harder,
        // heavier object than the button it replaces. The stroked one is drawn
        // at the same weight as the mic, so the two are siblings.
        case .handsFree: return "stop"
        }
    }

    /// Sized by eye against the mic rather than by matching point sizes: a
    /// square reads larger than a tall shape of the same nominal size, because
    /// it fills the corners of its box where the mic's silhouette does not.
    private var glyphPointSize: CGFloat {
        phase == .handsFree ? glyphSize * 0.90 : glyphSize
    }

    private var press: some Gesture {
        // minimumDistance 0 so `onChanged` fires on touch down; that first
        // change IS the press, which is what lets the recorder start before any
        // threshold has been met.
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard pressStart == nil else { return }
                pressStart = Date()
                onPressBegan()
            }
            .onEnded { _ in
                let elapsed = pressStart.map { Date().timeIntervalSince($0) } ?? 0
                pressStart = nil
                onPressEnded(elapsed)
            }
    }
}

/// "." → ".." → "..." while the microphone is opening (0068).
///
/// Opening the mic costs about a second, nearly all of it in
/// `AVAudioSession.setActive`, and no amount of cleverness makes that free —
/// other apps have the same wait. What they do differently is stagger the
/// feedback across it, so nobody is left wondering whether the press landed:
/// a haptic on touch, something moving during the wait, and a second, distinct
/// beat when recording actually begins.
///
/// This is the middle one. The dots reserve the width of three so the row does
/// not twitch as they cycle.
struct WarmingDots: View {
    @State private var count = 1
    private let ticker = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        Text("...")
            .hidden()
            .overlay(alignment: .leading) {
                Text(String(repeating: ".", count: count))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .font(.amCaption)
            .onReceive(ticker) { _ in count = count % 3 + 1 }
            .accessibilityHidden(true)
    }
}
