import SwiftUI

/// The intercept's microphone: tap to record, tap again to stop.
///
/// One grammar, on purpose. This control shipped for a while as a dual
/// tap-or-hold (0068): the recorder started on touch down and the gesture was
/// classified at release against a 0.5s threshold. On device the threshold
/// misread real thumbs in both directions — a lingering tap stopped instantly
/// and transcribed half a second of nothing, a brisk hold did not stop on
/// release — and the custom `DragGesture` it needed could be cancelled without
/// `onEnded` (the first-run permission alert steals the touch), stranding the
/// screen mid-"hold" with no finger on it. A plain button has none of those
/// states to get stuck in, and its action fires on touch up, which no system
/// takeover can half-deliver.
///
/// There is still no cancel: nothing is sent anywhere, the words land in a
/// field you can edit, and the one gesture that could destroy them was the
/// only irreversible thing here (0068).
struct TapToSpeakMic: View {
    var diameter: CGFloat = 104
    var glyphSize: CGFloat = 32
    /// Whether a recording session is open. The disc is a mic at rest and a
    /// stop button while recording, because the same disc is what ends the
    /// session it started.
    var isRecording: Bool = false

    var onTap: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            disc.contentShape(Circle())
        }
        // `.pressable`, not `.plain`: the same flat rendering, plus the press
        // give. The action fires on touch up, so without it a finger resting
        // on the disc saw nothing at all — and a control that does not
        // acknowledge touch is a control people press twice, which here means
        // start-then-stop and a half-second recording of nothing.
        .buttonStyle(.pressable)
        // The label carries the toggle for VoiceOver; the sighted equivalent
        // is the mic-to-stop glyph swap.
        .accessibilityLabel(isRecording ? "Stop recording" : "Record your reason")
    }

    private var disc: some View {
        Image(systemName: isRecording ? "stop" : "mic")
            // The mic becoming a stop button is the clearest moment in the
            // flow, so it gets a real transition rather than a swap.
            .contentTransition(.symbolEffect(.replace))
            // Pinned: the hero glyph inside a fixed disc (0060 sanctions the
            // mic as one of the few places a point size survives).
            //
            // The stop is an outline, not `stop.fill` — a solid square carries
            // far more ink than a mic outline — and sized by eye at 0.90: a
            // square reads larger than a tall shape of the same nominal size,
            // because it fills the corners of its box where the mic's
            // silhouette does not.
            .font(.system(size: isRecording ? glyphSize * 0.90 : glyphSize,
                          weight: .regular))
            .foregroundStyle(Tokens.onChip)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(Tokens.chip))
            .scaleEffect(isRecording && !reduceMotion ? 1.04 : 1)
            .motion(Motion.response, value: isRecording)
    }
}

/// "." → ".." → "..." while the microphone is opening (0068).
///
/// Opening the mic costs about a second, nearly all of it in
/// `AVAudioSession.setActive`, and no amount of cleverness makes that free —
/// other apps have the same wait. What they do differently is stagger the
/// feedback across it, so nobody is left wondering whether the tap landed:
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
