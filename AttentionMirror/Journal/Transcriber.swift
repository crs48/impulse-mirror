import Foundation
import Speech

/// On-device transcription (0012). Uses `SFSpeechRecognizer` forced on-device
/// (iOS 17+). The iOS 26 `SpeechAnalyzer`/`SpeechTranscriber` rung can slot in
/// later without changing call sites. Never sends audio off the device.
enum Transcriber {
    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    /// Returns the transcript, or nil if on-device recognition isn't available
    /// for this locale (caller marks the entry "deferred" and may retry later).
    static func transcribe(_ url: URL, locale: Locale = .current) async -> String? {
        guard await requestAuthorization(),
              let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.supportsOnDeviceRecognition
        else { return nil }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true

        return await withCheckedContinuation { cont in
            var finished = false
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal, !finished {
                    finished = true
                    cont.resume(returning: result.bestTranscription.formattedString)
                } else if error != nil, !finished {
                    finished = true
                    cont.resume(returning: nil)
                }
            }
        }
    }
}
