import Foundation
import AVFoundation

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
        rec.record()
        try? (url as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)
        recorder = rec
        startedAt = Date()
        isRecording = true
        return name
    }

    /// Stops recording; returns the duration in seconds.
    func stop() -> Double {
        recorder?.stop()
        let duration = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        recorder = nil
        startedAt = nil
        isRecording = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false)
        #endif
        return duration
    }
}

enum JournalStore {
    static func deleteFile(for entry: JournalEntry) {
        guard let rel = entry.fileRelPath else { return }
        try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
    }
}
