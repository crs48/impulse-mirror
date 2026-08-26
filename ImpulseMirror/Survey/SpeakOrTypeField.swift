import SwiftUI

/// The answer row of a survey card (0082 screens 1f/1g, 0081 board 1b): a
/// free-text field with the "Speak or type" caption and the small mic disc —
/// the intercept's compose-bar grammar (0068), reused whole. Typing goes
/// straight into the field; the mic records via `SpeechCapture` and the
/// transcript appends to whatever is there.
///
/// Provenance is reported, not stored: the owner receives
/// `onVoiceContribution` / `onKeyboardContribution` and resolves an
/// `InputMethod` when the answer commits (0071's truth table — `mixed` the
/// moment both contribute).
struct SpeakOrTypeField: View {
    @Binding var text: String
    var prompt: String = SurveyCopy.answerPlaceholder
    var onVoiceContribution: () -> Void = {}
    var onKeyboardContribution: () -> Void = {}

    @State private var capture = SpeechCapture()
    /// The next draft change is transcription landing, not typing.
    @State private var ignoreNextDraftChange = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            TextField(prompt, text: $text, axis: .vertical)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(2...6)
                .onChange(of: text) { old, new in
                    guard old != new else { return }
                    if ignoreNextDraftChange {
                        ignoreNextDraftChange = false
                    } else {
                        onKeyboardContribution()
                    }
                }

            HStack(spacing: 12) {
                if capture.nothingHeard {
                    Text(SurveyCopy.nothingHeard)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                } else if capture.transcribing {
                    Text(SurveyCopy.transcribing)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                } else if capture.isRecording {
                    if capture.micWarming {
                        WarmingDots()
                    } else {
                        RecordingTrace(color: Tokens.textPrimary,
                                       active: !reduceMotion,
                                       width: nil, height: 20)
                    }
                } else {
                    Text(SurveyCopy.speakOrType)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textTertiary)
                }
                Spacer(minLength: 0)
                // The same control as the intercept's compose mic, at the same
                // size, with the same held glyph: the words travel towards it.
                HoldToSpeakMic(diameter: 38, glyphSize: 16,
                               phase: capture.phase,
                               isWarming: capture.micWarming,
                               heldGlyph: "arrow.up",
                               onPressBegan: capture.pressBegan,
                               onPressEnded: capture.pressEnded,
                               onTap: capture.tap)
            }
        }
        .onAppear {
            capture.onTranscript = { transcript in
                ignoreNextDraftChange = true
                text = text.isEmpty ? transcript : "\(text) \(transcript)"
                onVoiceContribution()
            }
        }
        .onDisappear { capture.abandon() }
        .animation(reduceMotion ? nil : .snappy(duration: 0.18),
                   value: capture.isRecording)
    }
}
