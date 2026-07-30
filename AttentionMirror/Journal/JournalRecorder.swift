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

    /// Begins recording; returns the relative file name.
    func start() throws -> String {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default)
        try session.setActive(true)
        #endif

        let name = "\(UUID().uuidString).m4a"
        let url = Self.url(forRelPath: name)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
        ]
        let rec = try AVAudioRecorder(url: url, settings: settings)
        rec.isMeteringEnabled = true   // so the UI can draw a live level waveform
        rec.record()
        try? (url as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)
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

    /// The current input level, 0…1, for a live waveform. Maps the recorder's dBFS
    /// average power (−50 dB floor → 0 dB) onto a linear-ish 0…1. Returns 0 when not
    /// recording so the waveform rests flat.
    func level() -> CGFloat {
        guard let rec = recorder, rec.isRecording else { return 0 }
        rec.updateMeters()
        let db = rec.averagePower(forChannel: 0)   // roughly −160…0
        let floor: Float = -50
        guard db > floor else { return 0 }
        return CGFloat((db - floor) / -floor)      // −50→0, 0→1
    }

    /// Stops recording; returns the duration in seconds.
    func stop() -> Double {
        recorder?.stop()
        let duration = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        recorder = nil
        startedAt = nil
        isRecording = false
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false)
        #endif
        return duration
    }
}
