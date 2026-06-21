# Attention Mirror — Reflective Journaling (Audio / Video / Text)

> **Status:** Exploration (longer-term). Turn the intervention into an *optional*
> moment to journal — type a phrase, **speak an audio diary**, or even record
> **video** — then transcribe and surface recurring patterns, **all on-device**.
> Extends the reflection from [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
> and the custom-reason/canonical-tagging ladder from
> [0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md); governed by
> the sensitive-data rules of [0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md)
> and Pro-gated per [0006](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md).

> **Implemented (v1, this pass):** `JournalEntry` + encrypted audio capture + on-device transcription + the text/audio composer + the journal list + Face ID + the 'Say more' affordance. Deferred: theme extraction (v2) and video (v3).

## Problem Statement

The intervention is already a pause to ask "why?" The idea here: let that pause
*optionally* become a real moment of reflection — a journal entry. At the prompt,
a user could:

- tap **one word/phrase** (the existing reasons — fast path, 0001), or
- **type** their own phrase (custom reasons, 0003), or
- **speak** a short audio diary about what they're feeling right now, or
- **record video**, or
- just **write** more.

The app would **record, log, transcribe** the entry, and over time **pull out
common patterns** across transcripts ("you often mention feeling lonely late at
night"). The user is "quite drawn to audio or even video."

Two hard constraints make or break this:

1. **It must stay completely optional and never slow the fast path.** The whole
   product rests on a short, dismissible reflection (0001's PNAS finding). A
   journaling option that adds friction to *every* open would undermine the core.
2. **Recordings of you talking about your feelings — possibly while opening a
   sensitive/NSFW app (0002) — are the most sensitive data the app will ever
   hold.** Anything less than fully on-device, encrypted, and excluded from
   sharing/research would betray the privacy promise that makes the product
   trustworthy.

## Executive Summary

- **Model it as an *optional depth*, not a new default.** The reflection's
  progressive disclosure (0003/0005) already goes: tap a reason → type a custom
  one → go deeper. Journaling (text → audio → video) is the next rung, reached by
  an explicit "say more / 🎙️" affordance. **Proceed/Dismiss stay one tap away at
  every rung** — journaling never gates the open.
- **Transcribe entirely on-device, with a version ladder.** iOS 26+:
  **`SpeechAnalyzer` + `SpeechTranscriber`** — Apple's new modular, long-form,
  fully on-device transcriber, the successor to `SFSpeechRecognizer`
  ([WWDC25: SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/),
  [Callstack: on-device SpeechAnalyzer](https://www.callstack.com/blog/on-device-speech-transcription-with-apple-speechanalyzer)).
  iOS 17–25: **`SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`**.
  Neither available / unsupported locale → **store audio, transcribe later**. This
  mirrors 0003's tagging ladder.
- **Extract patterns on-device too** (the same ladder as 0003): **Foundation
  Models** (iOS 26+) for themes/summaries ("recurring: anxious about work"),
  **`NaturalLanguage`** (all devices) for keywords/embeddings/sentiment as the
  fallback — and map themes to **canonical reasons** so journals feed the *same*
  mirror as the buttons.
- **Privacy is non-negotiable and is the moat.** Capture (`AVAudioRecorder` /
  `AVCaptureSession`), transcription, and pattern extraction all happen **on
  device**; media files are stored encrypted (`FileProtection.complete`) in the
  app container, referenced (not embedded) from SwiftData; **Face ID** locks
  sensitive entries; journals tied to a **sensitive target (0002) inherit the hard
  gate** — never shared (0007), never in the research pipeline (0008).
- **Lead with audio + text; defer video.** Audio is the user's draw and the right
  fit for an in-the-moment emotional dump — low friction, hands-free, captures
  tone, smaller files. Video is richer but far higher friction (self-conscious,
  large, the scariest privacy-wise) — make it a clearly later, opt-in option.
- **Phase it (it's a longer-term project):** v1 capture + transcribe + search →
  v2 on-device theme extraction into the mirror → v3 video. **Pro-gated** (0006).
- **There's real therapeutic grounding.** Expressive writing (Pennebaker) and
  **affect labeling** — "name it to tame it" — both show benefits from putting
  feelings into words; voice lowers the barrier versus typing. This makes the
  feature genuinely valuable, not just more data.

## Current State In The Repository

The reflection + data seams this extends already exist (0001/0003/0009):

- [`AttentionMirror/Model/Attempt.swift`](../../AttentionMirror/Model/Attempt.swift)
  — carries `reasonLabel`, `canonicalKey`, and **`surface`**; a journal entry
  attaches to an `Attempt` (or stands alone) and reuses `canonicalKey` so themes
  roll into the mirror.
- [`AttentionMirror/Reflection/ReflectionView.swift`](../../AttentionMirror/Reflection/ReflectionView.swift)
  — the two-zone screen; the journaling affordance lives in the control layer
  *below* the reasons, never above Proceed/Dismiss. (`isDemo` shows the pattern of
  surface-conditional behavior.)
- **0003's canonical tagging ladder** (Foundation Models → `NaturalLanguage` →
  manual) is the *same* infrastructure theme-extraction needs — reuse it.
- **0002's `isSensitive` / privacy modes** — the hard gate for journals on
  sensitive targets.
- **0006's `Entitlements.isPro`** — journaling is a Pro depth.
- **0004's check-ins** could also accept a voice note later (same component).

No capture/transcription code exists yet. Proposed additions:

```
AttentionMirror/
  Journal/
    JournalEntry.swift        # @Model: kind, fileURL, transcript, status (SwiftData)
    Recorder.swift            # AVAudioRecorder (audio) / AVCaptureSession (video)
    Transcriber.swift         # SpeechAnalyzer (26+) → SFSpeechRecognizer → defer
    ThemeExtractor.swift      # Foundation Models / NaturalLanguage → canonical themes
    JournalComposer.swift     # the optional "say more" UI (text/audio/video)
    JournalStore.swift        # encrypted media file mgmt + retention
  Reflection/
    ReflectionView.swift      # + a non-blocking "say more 🎙️" affordance
```

## External Research

### On-device transcription

- **`SpeechAnalyzer` + `SpeechTranscriber` (iOS 26+)** — modular, long-form,
  **fully on-device**; language assets via the system catalog; the stated
  successor to `SFSpeechRecognizer`; not back-portable
  ([WWDC25](https://developer.apple.com/videos/play/wwdc2025/277/),
  [Callstack](https://www.callstack.com/blog/on-device-speech-transcription-with-apple-speechanalyzer),
  [swift-scribe — fully local reference app](https://github.com/FluidInference/swift-scribe)).
- **`SFSpeechRecognizer`** (iOS 10+/13+) with `requiresOnDeviceRecognition = true`
  — the offline fallback for pre-26; locale-dependent, weaker on long-form
  ([Picovoice: iOS speech recognition 2026](https://picovoice.ai/blog/ios-speech-recognition/)).
- **Capture:** `AVAudioRecorder` (audio), `AVCaptureSession`/`AVCaptureMovieFileOutput`
  (video). Permissions: `NSMicrophoneUsageDescription`,
  `NSSpeechRecognitionUsageDescription`, and (video) `NSCameraUsageDescription`.

### Pattern / theme extraction (reuse 0003's ladder)

- **Foundation Models** (on-device LLM, iOS 26+) — themes, summaries, "what keeps
  coming up." Already the top rung of 0003's tagging ladder.
- **`NaturalLanguage`** — on-device keyword extraction, word embeddings, sentiment
  — works on all modern devices; the fallback.

### Prior art (the audio-journal + patterns space)

- **Voice Diary** uses **Apple Intelligence Foundation Models on-device** for
  private, local processing ([App Store](https://apps.apple.com/us/app/voice-diary-keep-moments/id824861783)).
- **Audionotes** lets you "search by words or themes… see patterns in moods,
  triggers, or wins" and ask "how has my mood changed this week"
  ([audionotes journaling](https://www.audionotes.app/journaling)).
- **Day One** (audio + transcription across Apple devices), **Apple Journal**,
  **Rosebud** — establish the audio-journal-with-insights category
  ([journaling-habit roundup](https://journalinghabit.com/6-free-recording-apps-audio-journaling/)).
- Our differentiator: journaling **anchored to the moment of reaching for an app**
  ("what you said when you went to open Instagram"), fully private, feeding the
  attention mirror.

### Therapeutic grounding

- **Expressive writing** (Pennebaker paradigm): writing about emotions has
  measurable wellbeing benefits.
- **Affect labeling** ("name it to tame it"): putting feelings into words reduces
  their grip — exactly what an in-the-moment "what am I feeling?" prompt does.
  Voice lowers the barrier to labeling versus typing.

## Key Findings

1. **Optional depth, not a new default.** Journaling is a rung the user *opts
   into*; the fast path (tap reason → Proceed/Dismiss) is untouched. This is the
   only way to add it without eroding 0001's core.
2. **Audio is the sweet spot; video is a later, heavier option.** Speaking a
   feeling in the moment is low-friction and emotionally rich; filming yourself is
   not.
3. **Everything on-device, or don't ship it.** Capture, transcription, and theme
   extraction must be local. Sensitive-target journals inherit 0002's hard gate.
   This is both an ethical must and the product's strongest differentiator.
4. **Reuse the 0003 ladder twice** — once for transcription (SpeechAnalyzer →
   SFSpeechRecognizer → defer), once for themes (Foundation Models →
   NaturalLanguage). Themes map to canonical reasons → one mirror.
5. **Storage is a real system** — media accumulates; need encryption, size
   visibility, retention, and a "keep transcript, delete audio" option.
6. **It's genuinely therapeutic** (expressive writing / affect labeling), which
   justifies the build beyond "more data."
7. **Phase it** — capture+transcribe first, patterns next, video last; Pro-gated.

## Options And Tradeoffs

### The optional-depth ladder (where journaling sits)

```mermaid
flowchart TD
    Prompt["Why are you opening this?"] --> Tap["Tap a reason (fast path)"]
    Tap --> Decide{Proceed / Never mind}
    Prompt --> More["“Say more…” (optional, Pro)"]
    More --> Text["Type a journal entry"]
    More --> Audio["🎙️ Record audio diary"]
    More --> Video["🎥 Record video (later)"]
    Text --> Decide
    Audio --> Decide
    Video --> Decide
    Decide -->|always one tap away| Out([open or back out])
    style More fill:#d6f5d6,stroke:#2e7d32
    style Decide fill:#fff3cd,stroke:#f9a825
```

### Modality

| Modality | Friction | Emotional richness | File size | Privacy risk | Verdict |
|---|---|---|---|---|---|
| **Text** | low | low–med | tiny | low | **v1** |
| **Audio** | low (hands-free, in-the-moment) | high (tone) | small | med | **v1, the lead** |
| **Video** | high (self-conscious, look at camera) | highest | large | highest | **defer (v3)** |

### Transcription ladder

| Tier | API | Availability | Notes |
|---|---|---|---|
| Best | `SpeechAnalyzer` + `SpeechTranscriber` | iOS 26+ | long-form, on-device, modular |
| Fallback | `SFSpeechRecognizer` (on-device) | iOS 17–25, locale-dependent | weaker on long audio |
| None | store audio, transcribe later | any | never block on transcription |

### Pattern extraction

| Tier | API | Output |
|---|---|---|
| Best | Foundation Models (26+) | themes, summaries, recurring motifs → canonical |
| Fallback | `NaturalLanguage` | keywords, embeddings, sentiment → canonical |

### Storage of audio after transcription

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Keep both audio + transcript (default)** | re-listen, re-transcribe, tone preserved | storage grows | **default, with retention controls** |
| Transcript-only (delete audio after) | tiny footprint | loses the voice | **opt-in setting** |
| Audio-only (no transcript) | private-est | no search/patterns | edge case |

## Recommendation

**Add journaling as an optional, Pro-gated *depth* of the reflection — text +
audio in v1, video later — captured, transcribed, and analyzed entirely
on-device, stored encrypted, never blocking the fast path, and inheriting 0002's
hard gate for sensitive targets. Map extracted themes to canonical reasons so
journals enrich the existing mirror. Phase the build.**

1. **UI:** a low-emphasis **"Say more 🎙️"** affordance in the reflection's control
   layer (below the reasons), opening a `JournalComposer` with **text / audio**
   tabs (video later). Proceed/Dismiss remain visible and one tap away.
2. **Capture:** `AVAudioRecorder` to an encrypted file in the app container;
   request mic + speech permissions in context, with plain-language copy.
3. **Transcribe (ladder):** `SpeechAnalyzer` (26+) → `SFSpeechRecognizer`
   on-device (17–25) → defer; run after recording, status tracked, never blocking.
4. **Store:** `JournalEntry` (SwiftData) holds `kind`, a file **reference**,
   `transcript`, `durationSec`, `status`; media files get `FileProtection.complete`
   and optional exclusion from iCloud backup; **Face ID** to view sensitive
   entries.
5. **Patterns (v2):** on-device `ThemeExtractor` (Foundation Models →
   `NaturalLanguage`) over the transcript corpus → recurring themes + sentiment,
   mapped to **canonical reasons** and surfaced in the mirror ("late-night opens
   often mention 'lonely'"). Strictly on-device.
6. **Privacy gate:** journals on a **sensitive target (0002)** are excluded from
   all sharing (0007) and the research pipeline (0008) by construction.
7. **Retention:** show storage used; offer "keep transcript, delete audio";
   per-entry delete; never auto-upload.
8. **Phase + price:** v1 (text+audio capture+transcribe+search) → v2 (themes) →
   v3 (video); a **Pro** depth (0006).

### Capture → transcribe → patterns (on-device)

```mermaid
sequenceDiagram
    actor User
    participant RV as Reflection ("Say more")
    participant Rec as AVAudioRecorder
    participant FS as Encrypted file (app container)
    participant TR as Transcriber (SpeechAnalyzer / SFSpeechRecognizer)
    participant TX as ThemeExtractor (FoundationModels / NaturalLanguage)
    participant DB as SwiftData

    User->>RV: tap "Say more 🎙️" (optional)
    RV->>Rec: start recording (mic permission)
    User->>Rec: speaks; taps stop (or dismisses anytime)
    Rec->>FS: write .m4a (FileProtection.complete)
    RV->>DB: JournalEntry(kind: audio, fileURL, status: transcribing)
    Note over TR: fully on-device
    TR->>FS: read audio
    TR->>DB: transcript + status: done
    TX->>DB: themes + sentiment → canonical reasons
    DB-->>User: mirror reflects recurring themes (nothing left the device)
```

### Journal entry lifecycle

```mermaid
stateDiagram-v2
    [*] --> Composing: opened "Say more" (optional)
    Composing --> Recording: start audio/video
    Composing --> Typing: text
    Recording --> Saved: stop
    Typing --> Saved: done
    Composing --> Cancelled: dismiss (always available)
    Saved --> Transcribing: on-device
    Transcribing --> Done: transcript ready
    Transcribing --> Deferred: no transcriber / unsupported locale
    Deferred --> Transcribing: retry later
    Done --> Analyzed: themes extracted (v2)
    Cancelled --> [*]
    Analyzed --> [*]
    Done --> [*]
```

### Data model (extends 0001/0003)

```mermaid
erDiagram
    ATTEMPT ||--o{ JOURNAL_ENTRY : "may include"
    JOURNAL_ENTRY ||--o{ THEME : "yields"
    THEME }o--|| CANONICAL_REASON : "maps to"
    JOURNAL_ENTRY {
        UUID    id
        UUID    attemptId        "nullable (standalone entries allowed)"
        string  kind             "text | audio | video"
        string  fileRelPath      "nil for text; media reference, not blob"
        string  transcript       "nil until transcribed"
        string  transcriptStatus "pending|transcribing|done|deferred|failed"
        double  durationSec
        bool    isSensitive      "inherits target's gate (0002)"
        date    createdAt
    }
    THEME {
        UUID    id
        UUID    journalEntryId
        string  label            "lonely, anxious, avoiding work…"
        UUID    canonicalReasonId
        double  sentiment        "-1..1 (NaturalLanguage)"
    }
```

## Example Code

> Illustrative, not compile-checked. iOS 17+; 26-only paths guarded.

**`JournalEntry` (SwiftData) — references media, never embeds it:**

```swift
import SwiftData
import Foundation

@Model final class JournalEntry {
    @Attribute(.unique) var id: UUID
    var attemptId: UUID?            // nil = standalone
    var kind: String               // "text" | "audio" | "video"
    var fileRelPath: String?       // relative path in the app container; nil for text
    var transcript: String?
    var transcriptStatus: String   // "pending" | "transcribing" | "done" | "deferred"
    var durationSec: Double
    var isSensitive: Bool          // inherits the target's gate (0002)
    var createdAt: Date

    init(attemptId: UUID?, kind: String, fileRelPath: String?, durationSec: Double,
         isSensitive: Bool) {
        self.id = UUID(); self.attemptId = attemptId; self.kind = kind
        self.fileRelPath = fileRelPath; self.transcript = nil
        self.transcriptStatus = kind == "text" ? "done" : "pending"
        self.durationSec = durationSec; self.isSensitive = isSensitive
        self.createdAt = Date()
    }
}
```

**Record audio to an encrypted file (never blocks the reflection):**

```swift
import AVFoundation

func startAudioJournal() throws -> URL {
    let dir = URL.applicationSupportDirectory.appending(path: "journal", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appending(path: "\(UUID().uuidString).m4a")
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
    ]
    let recorder = try AVAudioRecorder(url: url, settings: settings)
    recorder.record()
    Recorder.shared.active = recorder
    // Encrypt at rest:
    try (url as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)
    return url
}
```

**Transcription ladder (on-device only):**

```swift
enum Transcriber {
    static func transcribe(_ fileURL: URL, locale: Locale = .current) async -> String? {
        if #available(iOS 26, *) {
            // SpeechAnalyzer + SpeechTranscriber — long-form, fully on-device.
            if let text = try? await SpeechAnalyzerTranscriber.run(fileURL, locale: locale) { return text }
        }
        // Fallback: SFSpeechRecognizer forced on-device.
        if let r = SFSpeechRecognizer(locale: locale), r.supportsOnDeviceRecognition {
            let req = SFSpeechURLRecognitionRequest(url: fileURL)
            req.requiresOnDeviceRecognition = true          // never leaves the device
            return await withCheckedContinuation { cont in
                r.recognitionTask(with: req) { result, _ in
                    if let result, result.isFinal { cont.resume(returning: result.bestTranscription.formattedString) }
                }
            }
        }
        return nil   // store audio; mark "deferred"; transcribe later
    }
}
```

**Theme extraction reuses the 0003 ladder, maps to canonical reasons:**

```swift
func extractThemes(from transcript: String) -> [Theme] {
    if #available(iOS 26, *), FoundationModels.isAvailable {
        if let themes = try? FoundationModels.themes(in: transcript) {   // recurring motifs
            return themes.map { Theme(label: $0, canonical: CanonicalTagger.shared.tag($0)) }
        }
    }
    // Fallback: NaturalLanguage keywords + sentiment.
    let keywords = NaturalLanguageKeywords.top(transcript, k: 3)
    let sentiment = NaturalLanguageSentiment.score(transcript)
    return keywords.map { Theme(label: $0, canonical: CanonicalTagger.shared.tag($0), sentiment: sentiment) }
}
```

## Risks And Open Questions

- **Friction creep (top risk).** A journaling option must never slow the common
  open. **Mitigation:** opt-in affordance only, off the fast path; Proceed/Dismiss
  always one tap; default stays a single reason tap.
- **Extremely sensitive recordings.** Audio/video of you discussing feelings —
  maybe about a sensitive app (0002) — is the highest-stakes data here.
  **Mitigation:** fully on-device capture/transcription/analysis, `FileProtection.
  complete`, Face ID for sensitive entries, **hard-exclude from sharing (0007) and
  research (0008)**, no auto-backup of sensitive media.
- **Storage growth.** Audio/video accumulates fast. **Mitigation:** show storage
  used; "keep transcript, delete audio" option; per-entry delete; retention
  settings; compress audio (mono AAC).
- **Transcription accuracy / locale coverage.** On-device models vary by language
  and degrade on long/noisy audio. **Mitigation:** the ladder; store audio so a
  better model can re-transcribe later; let users edit transcripts.
- **iOS 26 gating.** Best transcription (SpeechAnalyzer) and themes (Foundation
  Models) are 26+. **Mitigation:** SFSpeechRecognizer + NaturalLanguage fallbacks;
  never hard-require 26.
- **The in-the-moment awkwardness.** Talking (let alone filming) when you just want
  to open Instagram is a big ask. **Mitigation:** audio over video; keep it
  genuinely optional and quick; it's for the moments you *want* to reflect.
- **Capturing others' voices/faces** in audio/video. **Mitigation:** it's a
  personal diary; copy should encourage solo use; on-device only limits exposure.
- **Permissions friction.** Mic/speech/camera prompts. **Mitigation:** request in
  context, only when the user chooses to record; clear rationale.
- **Open question — keep audio or transcript-only by default?** Lean keep-both with
  easy delete; offer transcript-only for the storage-conscious.
- **Open question — standalone journaling** (outside an open) or intervention-only?
  Start intervention-anchored (richest context); consider a standalone entry later.
- **Open question — is video worth it at all,** given friction/privacy/size? Defer
  and gauge demand before building.

## Implementation Checklist

**v1 — capture + transcribe + search (text + audio)**
- [ ] `JournalEntry` SwiftData model (kind, file reference, transcript, status,
      `isSensitive`); relationship to `Attempt`.
- [ ] Add a non-blocking **"Say more"** affordance to `ReflectionView` (Pro-gated);
      Proceed/Dismiss stay reachable.
- [ ] `JournalComposer` with **text** and **audio** tabs (video hidden for now).
- [ ] `AVAudioRecorder` capture to an **encrypted** file (`FileProtection.complete`);
      mic + speech permission strings + in-context requests.
- [ ] `Transcriber` ladder: `SpeechAnalyzer` (26+) → `SFSpeechRecognizer`
      on-device (17–25) → defer; run async, status-tracked, non-blocking.
- [ ] `JournalStore`: media file management, storage-used display, per-entry
      delete, "keep transcript, delete audio".
- [ ] Search journals by transcript text; **Face ID** for sensitive entries.
- [ ] **Hard-exclude** sensitive journals from 0007 sharing & 0008 research.

**v2 — patterns**
- [ ] `ThemeExtractor` (Foundation Models → `NaturalLanguage`) → themes + sentiment,
      mapped to **canonical reasons** (0003).
- [ ] Surface recurring themes in the mirror (e.g. "themes by time of day").

**v3 — video (later)**
- [ ] `AVCaptureSession` video capture + camera permission; same storage/transcribe/
      privacy rules; thumbnail + playback UI.

## Validation Checklist

- [ ] Journaling is **never** in the fast path: a normal open is still one reason
      tap + Proceed/Dismiss with no journaling step.
- [ ] Recording an audio diary writes an **encrypted** file in the app container
      and a `JournalEntry`; the entry is visible and playable.
- [ ] Transcription runs **on-device** (verify with a proxy: no network during
      transcription) and populates the transcript; unsupported locale → "deferred",
      not a crash.
- [ ] On iOS < 26, the `SFSpeechRecognizer` fallback works (or defers cleanly);
      no hard dependency on iOS 26.
- [ ] Sensitive-target journals require **Face ID** to view and are **absent** from
      any share/export and any aggregation path.
- [ ] "Keep transcript, delete audio" removes the media file and frees the space
      shown; per-entry delete removes file + record.
- [ ] **(v2)** themes map to canonical reasons and match the transcript content on
      spot-checks; extraction makes no network calls.
- [ ] Storage-used figure is accurate; nothing is auto-uploaded.

## References

- On-device speech: [WWDC25 — SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/) ·
  [Callstack — on-device SpeechAnalyzer](https://www.callstack.com/blog/on-device-speech-transcription-with-apple-speechanalyzer) ·
  [swift-scribe (local reference app)](https://github.com/FluidInference/swift-scribe) ·
  [Picovoice — iOS speech recognition 2026](https://picovoice.ai/blog/ios-speech-recognition/)
- Audio-journal prior art: [Voice Diary (on-device Foundation Models)](https://apps.apple.com/us/app/voice-diary-keep-moments/id824861783) ·
  [Audionotes journaling](https://www.audionotes.app/journaling) ·
  [Audio journaling roundup](https://journalinghabit.com/6-free-recording-apps-audio-journaling/)
- Internal: [0001 — Reflection](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0002 — Sensitive content gate](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0003 — Canonical tagging ladder](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md) ·
  [0007 — Sharing (excluded)](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md) ·
  [0008 — Research (excluded)](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
```
