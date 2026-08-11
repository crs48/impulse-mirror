import Foundation
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// On-device audio capture + file management for journal entries (0012). Files
/// live in the app container with complete file protection (encrypted at rest).
@MainActor
@Observable
final class JournalRecorder {
    static let shared = JournalRecorder()
    private init() {}

    private var recorder: AVAudioRecorder?
    private var startedAt: Date?
    var isRecording = false

    nonisolated static var directory: URL {
        let dir = URL.applicationSupportDirectory.appending(path: "journal", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static func url(forRelPath rel: String) -> URL { directory.appending(path: rel) }

    /// Delete stranded recordings (0054 audit). Audio should exist only for the
    /// seconds between recording and transcription; a crash or kill mid-flight
    /// orphans the file, and nothing else ever cleans this directory. Anything
    /// older than a day cannot still be in flight.
    nonisolated static func sweepOrphans(olderThan age: TimeInterval = 86_400) {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-age)
        let files = (try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? .distantPast
            if modified < cutoff { try? fm.removeItem(at: file) }
        }
    }

    func requestPermission() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        // AVAudioApplication/AVAudioSession are iOS-only (0034); on macOS the
        // capture-device prompt is the microphone permission.
        return await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }

    /// Do we already hold the mic permission, answered *synchronously* (0068).
    ///
    /// Hold-to-speak has to know this before the finger lands. Asking through
    /// `requestPermission()` raises the system alert, and the alert steals the
    /// touch: the finger comes up behind it, `onEnded` never fires, and a press
    /// that only dismissed a dialog is indistinguishable from a cancelled hold.
    /// So an ungranted press falls back to the tap path, which survives the
    /// round trip, and only a granted one arms a hold.
    nonisolated var permissionGranted: Bool {
        #if os(iOS)
        AVAudioApplication.shared.recordPermission == .granted
        #else
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        #endif
    }

    /// Touch the audio permission off the main thread while the screen is
    /// appearing, so the first press does not.
    ///
    /// This used to also activate an `.ambient` session, on the theory that a
    /// warm audio stack would shorten the 968ms `setActive` costs on a cold
    /// press. **That is gone, and it should not come back in this shape.** It
    /// was a free-floating `Task.detached` with no ordering against `start()`'s
    /// own session work, so on the first interaction both were in flight at
    /// once: if the ambient `setCategory` landed after the record one, the
    /// session ended up ambient with a recorder running on it, and the first
    /// tap silently did nothing. First-time-only, because the warm ran once.
    ///
    /// Two configurations of one audio session racing each other is not a bug
    /// to fix with ordering — awaiting the warm before starting would just make
    /// the first press pay for both. The optimisation was speculative, never
    /// measured as helping, and had already caused a main-thread freeze once.
    /// Now `start()` is the only thing that touches the session, and the press
    /// costs what it costs; the staged haptic, dots and second haptic exist to
    /// carry exactly that wait.
    func prepareForUse() {
        guard prepareTask == nil else { return }
        prepareTask = Task.detached(priority: .userInitiated) { [self] in
            permissionGranted
        }
    }

    /// The in-flight first touch of `AVAudioApplication`, kept so `start()` can
    /// **await** it rather than race it.
    private var prepareTask: Task<Bool, Never>?

    /// Whether the microphone permission is granted, asked exactly once per
    /// screen and never from two threads at the same time.
    ///
    /// The ordering is the point. `prepareForUse()` touches
    /// `AVAudioApplication` on a background thread as the screen appears, so
    /// the press does not pay for that first touch; `start()` used to touch it
    /// again, on the main actor, the moment a finger landed. On the first press
    /// those two overlap on the framework's lazy initialisation with nothing
    /// ordering them — a race that can only ever happen once, which is exactly
    /// the shape of a bug that shows up on the first press and not afterwards.
    ///
    /// Awaiting the same task costs nothing: it is the identical work, already
    /// running, on a thread that is not blocking the press.
    private func permissionIsGranted() async -> Bool {
        if let prepareTask { return await prepareTask.value }
        return await Task.detached(priority: .userInitiated) { [self] in
            permissionGranted
        }.value
    }

    /// A generation counter, bumped by anything that ends or supersedes a
    /// recording. An in-flight `start()` captures it and refuses to install
    /// itself if it has moved on — see below.
    private var startToken = 0

    /// Begin recording, doing every part that touches audio **off the main
    /// thread**, and return the relative file name (nil if it could not start).
    ///
    /// Nothing here may run before a finger is down. Everything that would
    /// make a press faster also takes the audio route: activating the session
    /// obviously, but `setCategory(.playAndRecord)` on an already-live session
    /// applies its exclusivity immediately, and `prepareToRecord()` readies the
    /// hardware. All three were tried on screen-appear and all three cut off
    /// whatever the user was listening to, for a screen they might close
    /// without ever speaking. **Nothing here may be moved earlier**, and a
    /// later attempt to warm a harmless `.ambient` session in advance raced
    /// this one and broke the first press instead — see `prepareForUse()`.
    ///
    /// So the cost is moved rather than avoided. The caller flips its own state
    /// and paints the hold instantly; this hops to a background executor for
    /// the session and the recorder, then comes back to install them. The press
    /// is immediate and audio begins a beat later — a beat during which nobody
    /// has started talking yet, because people do not speak on the same
    /// millisecond their thumb lands.
    func start() async -> String? {
        // Asked here, not by the caller. Gating the press on a permission read
        // meant a press before that read finished got no haptic and no hold at
        // all — the feature's own feedback waiting on a question nobody needed
        // answered yet. Granted is the overwhelmingly common case and returns
        // immediately; the first run pays for its alert here, where the cost
        // belongs.
        // Only ASK when we do not already have it. `requestRecordPermission()`
        // is an async round trip through a framework whose first use is the
        // very thing being debugged here, and asking for permission already
        // granted is pointless on every recording after the first anyway. The
        // synchronous property answers it for free.
        if await !permissionIsGranted() {
            guard await requestPermission() else {
                Log.interception.error("mic start refused: no permission")
                return nil
            }
        }

        startToken += 1
        let token = startToken

        let made = await Task.detached(priority: .userInitiated) { () -> (AVAudioRecorder, String)? in
            // 16 kHz mono, not 44.1: this audio exists only to be handed to a
            // speech recognizer and then deleted (0045), and speech energy
            // sits below 8 kHz, so 44.1 was 2.75x the samples for no gain and
            // a resample at the far end. Less to encode is less to set up.
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
            ]
            do {
                #if os(iOS)
                // `.record`, not `.playAndRecord`. Nothing on this screen ever
                // plays audio — the file is transcribed and thrown away — and
                // the narrower category has no output route to configure.
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .default)
                try session.setActive(true)
                #endif
                let name = "\(UUID().uuidString).m4a"
                let url = Self.url(forRelPath: name)
                let rec = try AVAudioRecorder(url: url, settings: settings)
                rec.isMeteringEnabled = true   // so the UI can draw a live meter
                // `record()` reports whether it actually started. Discarding
                // that Bool meant a refusal looked exactly like a success: a
                // live-looking session recording nothing, and an empty
                // transcript at the end with no explanation anywhere.
                if !rec.record() { Log.interception.error("mic start: record() refused") }
                try? (url as NSURL).setResourceValue(URLFileProtection.complete,
                                                     forKey: .fileProtectionKey)
                return (rec, name)
            } catch {
                // Only the failures are logged. The per-step timings that used
                // to sit here answered one question — `setActive` owns ~968ms
                // of a cold start and nothing in this app can shorten it — and
                // were noise on every recording after that. A start returning
                // nil is a press that visibly did nothing, and the reason for
                // that is never guessable after the fact.
                Log.interception.error(
                    "mic start failed: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }.value

        guard let (rec, name) = made else { return nil }
        // Cancelled, stopped, or superseded while we were starting. Do not
        // install it — that would strand a live microphone and a file nobody
        // is ever going to stop.
        guard token == startToken else {
            // The silent nil. Everything else that returns nil logs a reason;
            // this one returned empty-handed and said nothing, so a press that
            // armed and then fell back to idle left no trace at all.
            Log.interception.error("mic start superseded before it landed")
            rec.stop()
            try? FileManager.default.removeItem(at: Self.url(forRelPath: name))
            #if os(iOS)
            // `.notifyOthersOnDeactivation`, same as `release()`. Without it a
            // start that was superseded a moment after taking the audio route
            // leaves whatever it interrupted sitting silent.
            if !isRecording {
                try? AVAudioSession.sharedInstance().setActive(
                    false, options: .notifyOthersOnDeactivation)
            }
            #endif
            return nil
        }

        recorder = rec
        startedAt = Date()
        isRecording = true
        #if os(iOS)
        // The reflection can be a long, hands-off monologue — don't let auto-lock
        // stop the mic (with .complete protection a locked file also can't be written).
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        return name
    }

    /// The current input level, 0…1, for the recording meter. Returns 0 when
    /// not recording, so the meter rests flat.
    ///
    /// Two corrections over the naive reading, both because the naive reading
    /// meant only shouting moved the meter.
    ///
    /// The **floor is −42 dB, not −50**: a phone held at arm's length picks up
    /// a normal speaking voice at roughly −35 to −20 dBFS, so a −50 floor spent
    /// a sixth of its range on room tone nobody wants to see and squashed
    /// everything that matters into the top half.
    ///
    /// And the result is **curved, not linear**. Loudness is perceived
    /// logarithmically while dBFS is already logarithmic, so mapping it
    /// straight to a length reads as far too dead at the bottom; the exponent
    /// opens up the quiet end where ordinary speech actually lives.
    func level() -> CGFloat {
        guard let rec = recorder, rec.isRecording else { return 0 }
        rec.updateMeters()
        let db = rec.averagePower(forChannel: 0)   // roughly −160…0
        let floor: Float = -42
        guard db > floor else { return 0 }
        let linear = CGFloat((db - floor) / -floor)   // −42→0, 0→1
        return pow(linear, 0.6)
    }

    /// Stops recording; returns the duration in seconds.
    ///
    /// Deliberately does NOT deactivate the session — `release()` does, when
    /// the screen goes. The first activation is the expensive one, so handing
    /// the session back between two recordings on the same screen means paying
    /// that cost again for the second. Someone who discards a take and
    /// immediately re-records should not wait twice.
    func stop() -> Double {
        startToken += 1   // a start still in flight must not install itself
        recorder?.stop()
        let duration = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        recorder = nil
        startedAt = nil
        isRecording = false
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        return duration
    }

    /// Hand the microphone back. Call when the reflection screen is done.
    ///
    /// `.notifyOthersOnDeactivation` is the part that matters to somebody who
    /// was listening to something: it tells whatever we interrupted that it can
    /// resume, instead of leaving them to notice the silence and press play.
    func release() {
        // Stop first rather than bail. This used to `guard !isRecording`, which
        // meant the one case that most needs cleaning up — the screen going
        // away with the microphone still open — was the exact case it skipped,
        // leaving the session live, the idle timer disabled and somebody's
        // audio silenced for good.
        if isRecording { _ = stop() }
        startToken += 1
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false,
                                                       options: .notifyOthersOnDeactivation)
        #endif
    }
}
