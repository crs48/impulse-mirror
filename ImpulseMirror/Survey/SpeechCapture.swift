import Foundation
import SwiftUI

/// The speak half of a speak-or-type field (WP6), factored out of
/// `QuickReflectionView`'s mic wiring so the baseline survey and the closing
/// flow answer with the SAME machinery the intercept uses — `HoldToSpeakMic`
/// for the gesture, `JournalRecorder` for capture, `Transcriber` for words —
/// rather than a second dictation stack.
///
/// The press logic is a faithful adaptation of the intercept's (0068), and
/// every non-obvious rule below is that file's, kept for the same reasons:
///
/// - **Nothing gates the press.** State and haptic fire on touch down,
///   unconditionally; `JournalRecorder.start()` sorts out permission itself
///   and the hold is withdrawn if it comes back empty-handed.
/// - **Both grammars are one recording.** The recorder starts on touch down
///   and the mode is decided at release: under `HoldToSpeakMic.tapThreshold`
///   the press was a tap and the same recording carries on hands-free, so
///   nobody's first three words are lost to a gesture threshold.
/// - **A release can outrun `start()`.** Every resolution awaits the in-flight
///   start task before touching the file, or a short first hold (opening the
///   mic costs about a second) would stop a recording that had not begun.
/// - **A recording can outlive its press** — the permission alert steals the
///   touch. With no finger down and nobody resolving, it hands itself to the
///   hands-free flow, which has buttons.
/// - **No cancel** (0068): the words land in a text field the user can edit;
///   the only discard is leaving the screen (`abandon()`).
@MainActor
@Observable
final class SpeechCapture {
    /// Which grammar is live. `recorder.isRecording` cannot answer this — a
    /// hold and a hands-free session both have the mic open and resolve
    /// differently.
    enum Mode { case none, hold, handsFree }

    private(set) var mode: Mode = .none
    private(set) var transcribing = false
    /// A recording came back with no words in it — said out loud briefly,
    /// because silence is the one outcome the field cannot show by itself.
    private(set) var nothingHeard = false

    /// Transcribed words, ready to append. The owner decides how they join
    /// the draft (and marks the edit as voice, not typing).
    var onTranscript: (String) -> Void = { _ in }

    private let recorder = JournalRecorder.shared
    private var recordingRel: String?
    private var startTask: Task<Void, Never>?
    private var fingerDown = false
    private var noticeTask: Task<Void, Never>?

    var isRecording: Bool { mode != .none }
    /// Held, but the microphone is not open yet — the field shows dots
    /// rather than implying it is already listening.
    var micWarming: Bool { isRecording && recordingRel == nil }

    var phase: HoldToSpeakMic.Phase {
        switch mode {
        case .none:      return .idle
        case .hold:      return .holding
        case .handsFree: return .handsFree
        }
    }

    // MARK: - The three entry points `HoldToSpeakMic` needs

    func pressBegan() {
        if mode == .handsFree {
            Haptics.impact(.soft)
            Task { await startTask?.value; confirmRecording() }
            return
        }
        guard mode == .none else { return }
        fingerDown = true
        noticeTask?.cancel()
        nothingHeard = false      // a new attempt supersedes the last verdict
        mode = .hold
        Haptics.impact(.rigid)
        startTask = Task {
            let rel = await recorder.start()
            // Claimed for `.handsFree` as well as `.hold`: a quick release
            // turns this very recording into the hands-free session.
            guard mode != .none else {
                _ = recorder.stop()
                if let rel {
                    try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
                }
                return
            }
            recordingRel = rel
            guard rel != nil else { mode = .none; return }   // refused; do not pretend
            Haptics.impact(.light)
            // The recording outlived its press (permission alert, slow open):
            // hand it to the flow that has buttons — unless a release is
            // already resolving it, which is what `transcribing` means here.
            if !fingerDown, mode == .hold, !transcribing { mode = .handsFree }
        }
    }

    func pressEnded(_ elapsed: TimeInterval) {
        fingerDown = false
        guard mode == .hold else { return }
        if elapsed < HoldToSpeakMic.tapThreshold {
            // A tap: the recording carries on hands-free, audio intact.
            mode = .handsFree
        } else {
            // `transcribing` carries the UI out of the hold while `mode`
            // stays `.hold` until the recording has actually landed — the
            // in-flight `start()` bails on `.none` and would tear its own
            // recording down.
            transcribing = true
            Haptics.impact(.soft)
            Task { await startTask?.value; confirmRecording() }
        }
    }

    /// VoiceOver activation and any synthesized press: the tap path, which is
    /// fully accessible — starts a hands-free session, or ends the one running.
    func tap() {
        if mode == .handsFree {
            Task { await startTask?.value; confirmRecording() }
        } else if mode == .none {
            pressBegan()
            pressEnded(0)
        }
    }

    /// The only discard there is: leaving the screen mid-recording stops and
    /// drops it, so nothing strands a mic session or a stray file.
    func abandon() {
        guard recorder.isRecording else { return }
        _ = recorder.stop()
        if let rel = recordingRel {
            try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
        }
        recordingRel = nil
        mode = .none
    }

    // MARK: - Resolution

    private func confirmRecording() {
        _ = recorder.stop()   // also disowns any start still in flight
        mode = .none
        guard let rel = recordingRel else { transcribing = false; return }
        recordingRel = nil
        transcribing = true
        Task {
            let text = await Transcriber.transcribe(JournalRecorder.url(forRelPath: rel))
            transcribing = false
            if let text, !text.isEmpty {
                onTranscript(text)
            } else {
                reportNothingHeard()
            }
            // The audio has served its purpose — only the text is kept (0045).
            try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
        }
    }

    private func reportNothingHeard() {
        nothingHeard = true
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            nothingHeard = false
        }
    }
}
