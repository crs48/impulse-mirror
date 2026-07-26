import Foundation
import AVFoundation
import Speech

/// On-device transcription (0012). Never sends audio off the device.
///
/// iOS 26+ uses `SpeechAnalyzer`/`SpeechTranscriber`, which is built for long-form,
/// file-based audio and returns the *whole* transcript. The legacy
/// `SFSpeechRecognizer` path (pre-26, and a safety net) is kept but hardened:
/// it accumulates results rather than truncating, because `SFSpeechURLRecognitionRequest`
/// is a short-form dictation API and would collapse a multi-minute recording down to a
/// trailing fragment (the bug this file exists to avoid).
enum Transcriber {
    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    /// Returns the transcript, or nil if on-device recognition isn't available for
    /// this locale (caller drops the audio / may retry later).
    static func transcribe(_ url: URL, locale: Locale = .current) async -> String? {
        var raw: String?
        if #available(iOS 26, macOS 26, *) {
            raw = await transcribeModern(url, locale: locale)
        }
        if raw == nil {
            // Model unavailable for the locale, or the modern path threw — fall back.
            raw = await transcribeLegacy(url, locale: locale)
        }
        guard let raw, !raw.isEmpty else { return nil }
        let cleaned = tidy(raw)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// A deliberately conservative tidy of a raw transcript, run once at transcription
    /// time (Apple gives us no built-in filler removal — the only `TranscriptionOption`
    /// is profanity masking). Strips only unambiguous vocal fillers — tokens that are
    /// never English content words (um, uh, uhm, er/erm, hm, mm and their stretched
    /// forms) — so it can't change meaning. It does not touch stutters or discourse
    /// words like "like"/"you know", which can be literal. Whole-word and case-
    /// insensitive; then it repairs the seams (stray spaces, doubled punctuation) and
    /// recapitalizes if a leading filler was removed.
    static func tidy(_ text: String) -> String {
        var s = text
        func sub(_ pattern: String, _ replacement: String) {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        sub(#"(?i)\b(?:um+|uh+|uhm+|erm?|hm+|mm+)\b,?"#, "")   // fillers + any comma stuck to them
        sub(#"[ \t]{2,}"#, " ")                                // doubled spaces
        sub(#"\s+([,.!?;:])"#, "$1")                           // space before punctuation
        sub(#"([,.!?;:])(?:\s*\1)+"#, "$1")                    // doubled punctuation left behind
        sub(#"^[\s,]+"#, "")                                   // leading comma/space
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let f = s.first, f.isLowercase {                    // recapitalize if a lead filler was dropped
            s.replaceSubrange(s.startIndex...s.startIndex, with: f.uppercased())
        }
        return s
    }

    // MARK: iOS 26 — SpeechAnalyzer (long-form correct)

    @available(iOS 26, macOS 26, *)
    private static func transcribeModern(_ url: URL, locale: Locale) async -> String? {
        do {
            // Pick a supported locale: exact match, else any locale in the same language.
            let supported = await SpeechTranscriber.supportedLocales
            let want = locale.identifier(.bcp47)
            let chosen = supported.first { $0.identifier(.bcp47) == want }
                ?? supported.first { $0.language.languageCode == locale.language.languageCode }
            guard let useLocale = chosen else { return nil }

            let transcriber = SpeechTranscriber(locale: useLocale,
                                                transcriptionOptions: [],
                                                reportingOptions: [],
                                                attributeOptions: [])

            // Ensure the on-device model for this locale is installed (first run may download).
            if let downloader = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await downloader.downloadAndInstall()
            }

            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let audioFile = try AVAudioFile(forReading: url)

            // Consume results concurrently: finalized results are non-overlapping
            // segments, so appending them yields the complete transcript.
            let collector = Task { () -> String in
                var acc = AttributedString()
                for try await result in transcriber.results where result.isFinal {
                    acc.append(result.text)
                }
                return String(acc.characters)
            }
            // If anything below throws, the collector is still awaiting `transcriber.results`;
            // cancel it so the detached task can't outlive this call.
            defer { collector.cancel() }

            if let last = try await analyzer.analyzeSequence(from: audioFile) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }

            let text = try await collector.value.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
    }

    // MARK: Legacy — SFSpeechRecognizer (pre-26 / fallback)

    private static func transcribeLegacy(_ url: URL, locale: Locale) async -> String? {
        guard await requestAuthorization(),
              let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.supportsOnDeviceRecognition
        else { return nil }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true

        return await withCheckedContinuation { cont in
            let lock = NSLock()
            var finished = false
            var best = ""
            func finish() {
                lock.lock()
                let first = !finished; finished = true
                let value = best
                lock.unlock()
                if first { cont.resume(returning: value.isEmpty ? nil : value) }
            }
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let result {
                    // formattedString is cumulative; keep the longest we've seen so a
                    // late (shorter) segment can't clobber the full transcript.
                    let s = result.bestTranscription.formattedString
                    lock.lock(); if s.count >= best.count { best = s }; lock.unlock()
                    if result.isFinal { finish() }
                } else if error != nil {
                    finish()   // return whatever we accumulated, not nil
                }
            }
            // Generous absolute cap so we never hang — return the accumulated text,
            // never a hard nil that would silently drop a long recording.
            DispatchQueue.global().asyncAfter(deadline: .now() + 300) {
                task.finish()
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { finish() }
            }
        }
    }
}
