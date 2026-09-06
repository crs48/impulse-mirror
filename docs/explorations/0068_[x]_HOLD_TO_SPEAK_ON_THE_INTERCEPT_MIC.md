# Hold To Speak On The Intercept Mic

> **PARTIALLY REVERTED (2026-09-02).** The hold grammar — record on touch
> down, classify tap vs hold at release against the 0.5s threshold — was
> removed after device testing: the threshold misread real thumbs in both
> directions, and the custom `DragGesture` could be cancelled without
> `onEnded` (the first-run permission alert does exactly that), wedging the
> screen mid-hold. The mic is a plain tap-toggle button again
> (`TapToSpeakMic`, whose header carries the condensed rationale). The rest
> of this document's decisions survive it: the stop-on-the-same-disc
> hands-free flow, no cancel gesture, record-before-classify's successor
> (state before the slow `start()`), the warming dots, the three-beat
> haptics, and the segment meter.

## Problem Statement

The intercept's hero mic is a **tap** control today. Tap it and the screen
enters a hands-free recording state: a live waveform in the middle, and a pair
of 56pt discs in the footer — ✕ to discard, ✓ to transcribe into the field.
That is four deliberate acts for one sentence: tap, speak, aim at the check,
tap.

The ask is to add the gesture everybody already has in their thumbs from
WhatsApp, Telegram, and iMessage:

- **hold** the mic to record,
- **release** to send,
- **swipe** away to cancel,
- with a **moving halo** around the disc while the finger is down,
- and **no ✕/✓ during the hold**, because the release already resolves it.

The tap flow must survive unchanged. This is an addition, not a replacement:
one control, two grammars, decided by how long the finger stays down.

The interesting problems are not "how do I attach a gesture". They are:

1. **When does the recorder actually start?** Wait for a long-press threshold
   and you eat the first 400ms of speech, which is exactly where "because I'm
   bored" lives.
2. **How does one control host two grammars without a fork in the user's
   head?** The screen must not decide the mode before the user has.
3. **How does the layout not move under a finger that is already on it?** The
   current footer swaps its entire contents when `isRecording` flips.
4. **What carries "you are about to cancel" in a palette with no accent colour
   and no red?**

## Executive Summary

Record on **touch-down**, decide the mode on **release**.

That single inversion dissolves problems 1 and 2 at once. The recorder starts
the instant the finger lands, so no words are lost, and the screen stays
provisional until the finger lifts. Then:

| Release condition | Outcome |
| --- | --- |
| lifted in under 0.5s | **tap** — the recording carries on hands free; the disc becomes a stop button |
| lifted after 0.5s | **send** — stop, transcribe into the field |

A tap and a hold are therefore *the same recording*, resolved differently. The
user never chooses a mode; they express one. There is no third outcome: cancel
was designed, built, and removed (see the section below).

Around this:

- **One control, three states.** A mic at rest; a filled mic (hero) or a send
  arrow (compose bar) while held; a stop button hands free. The screen never
  rearranges itself around a recording — that reflex caused three separate
  bugs, and the rule that replaced it is **a recording is a state of the
  button, not a state of the screen.**
- **A segment meter carries the level**, and the disc reads none at all.
  Fifteen bars lighting from the centre outward, the middle one tallest and
  tapering to a dot at either end, so the lit shape is a pyramid rather than a
  block with rounded corners. Unlit bars are circles at `chartMuted`'s weight.
  It sits above the disc on the hero and spans the row up to the disc in the
  compose bar — both placements chosen to clear the hand making the sound.

  It replaced a halo, after about eight of them. That is the longest single
  thread in this work and it has its own section below; the short version is
  that the halo failed for a reason about the design system rather than about
  this screen. **This app is flat fills and hard edges, so softness is a
  foreign material in it** — opacity and blur are weak here whatever colour
  they are made of. A hard-edged meter landed on the first try.

- **Nothing is written on the screen while recording.** The disc says it. Both
  waveforms, both state lines and the ✕/✓ pair were removed as second and third
  tellings of one fact. The one exception is a row of dots while the microphone
  is still opening, which says the thing the disc cannot: not yet.
- **Feedback never waits on anything.** The press takes state and haptic
  unconditionally — no framework call, no permission read, not even a cached
  one. Gating it on a permission answer made the first press of the app sit
  silent for seconds.
- **Opening a microphone costs about a second and nothing can shorten it.**
  `setActive` alone is ~968ms of it, measured. Three attempts to pay that cost
  in advance each broke something worse: the user's music, the main thread, and
  the first press. What covers the wait instead is staged feedback — a haptic
  on touch, dots while it opens, a lighter haptic when it is actually live.
- **No data model change.** Whether the words arrived via hold or tap is a UI
  detail, not a fact about the reach. `inputMethod` stays `spoken`/`typed`/`mixed`.

## What shipped, and what this document gets wrong (2026-08-09)

**Read this before the rest.** The design below was right about its core
mechanic and wrong about most of its furniture. Several rounds of device
testing removed, in order: the middle waveform, cancel, the ✕/✓ pair, the
compose bar's waveform, and every string shown while recording.

**What the screen actually is now.** One disc. It shows a mic at rest; a filled
mic (hero) or a send arrow (compose bar) while a finger holds it; a stop button
during a hands-free session. A segment meter reads the level beside it.
Holding and releasing keeps the words; tapping starts a session that a second
tap ends; leaving the screen ends it either way. Dots appear while the
microphone is still opening, and nothing else is ever written on the screen.

The core mechanic survived every round intact: **record on touch-down, decide
the mode at release.** Everything that was removed was decoration around it.

### Superseded: cancel, and the ✕/✓ pair

Two whole pieces of this document describe things that no longer exist. Read
the rest with that in mind.

**Slide-left-to-cancel is gone**, and with it the threshold, the hysteresis,
the selection haptic, the ✕ anchor, the armed styling, the RTL flip and two
goldens. The reasoning that killed it: WhatsApp and Telegram need cancel
because a voice message goes to a *person* — irreversible, with social stakes.
Here nothing is sent anywhere. The audio is transcribed on-device into an
editable field and then deleted, so a bad take is text you clear, and Google
Translate and the dictation helpers skip cancel for exactly that reason.

The decisive argument was not simplicity though. **Cancel was the only
destructive path in the feature**: a mis-slide permanently destroyed words the
user meant to keep, with no undo. Removing it leaves a gesture that cannot lose
anything. Discard survives where it is visible and deliberate — leaving the
screen mid-recording — rather than as a hidden gesture firing on a threshold
you can cross by accident.

The known cost, accepted: someone who lives in WhatsApp will slide left and be
surprised when it sends. That is recoverable; the text is right there.

**The hands-free flow no longer swaps the screen.** It used to put a waveform
in the middle and replace the mic with a ✕/✓ pair. Now the disc stays exactly
where it is and its glyph becomes a stop button (with a symbol replace
transition — that swap is the clearest moment in the flow). Pressing it again
finishes.

**And then the words and the waveforms went too** (2026-08-09). The compose
bar's inline status — its line of text and its compact waveform — is deleted,
along with `RecordingWave` itself, which had no callers left. For a while the
disc carried the whole message alone, with a halo breathing around it. The
halo is gone as well now; what carries the level is a segment meter, and the
section below is the whole of that argument.

The dots survive, and only the dots, because they are the one thing the disc
cannot say: that the microphone is not open *yet*, so words spoken now are not
being captured. That is information, not decoration, which is the whole test.

Consequences that ripple through the sections below: `isHolding` is a
three-state `phase`; both flows say `Release to send` / `Listening…` rather
than a split copy that existed only because the hero had no ✕ anchor to teach
cancel with; and the compose bar is meter-plus-send with nothing on its left.

### Superseded: the halo, and what replaced it

The design below describes a sand halo around the disc. **There is no halo.**
Around eight were built and every one was rejected on sight: a rotating arc
(read as something orbiting the disc), a stroked ring (a border on the
button), a soft radial gradient in ink (a drop shadow under it), then sand at
a range of opacities, rest sizes and gain curves, which read as not much at
all.

The first diagnosis was about colour, and it was true as far as it went: on a
warm off-white ground anything darker than paper reads as dirt, never as
light, so a glow is a shadow wearing a different name. Sand — the disc's own
colour, and lighter than ink — answered that, and still did not land.

The real diagnosis was Ananta's, and it is the more useful one: **this app is
flat fills and hard edges, so softness is a foreign material in it.** Opacity
and blur are weak here whatever colour they are made of. That is a claim about
the design system rather than about this screen, and it is the thing to carry
forward — the next time something here seems to want a soft glow, it probably
wants a hard-edged object instead.

What replaced it is a **segment meter** (`RecordingTrace`): fifteen bars
lighting from the centre outward, the middle tallest, tapering to a dot at
either end so the lit shape is a pyramid rather than a block with rounded
corners; unlit bars are circles at `chartMuted`'s weight. It came out of a
tuner mock-up Ananta drove directly, and the constants in the code are the
ones they landed on. It works for the reason the halos did not: it is made of
the same stuff as the dot charts, so it reads as coming from the same
designer.

Two things it needed that the mock-up did not reveal, because a mock-up is fed
a clean sine and a microphone is not:

- **Asymmetric smoothing** — the level rises about three times as fast as it
  falls, so a word arrives promptly and the gap after it decays rather than
  dropping out.
- **A fractional lit edge** — the outermost lit segment fades in over its last
  half step instead of appearing whole. Without it, quantising a spiky meter
  into fifteen buckets made the ends flicker.

Sensitivity moved with it: `JournalRecorder.level()` floors at −42 dB and
applies `pow(linear, 0.6)`, because at the old −50 dB floor a normal speaking
voice barely moved the meter.

**The elapsed clock went too.** A `mm:ss` counter ran in the compose row for a
while as the thing that said "recording" there. One meter says it in both
places now, which is one fewer vocabulary for one fact. If duration is ever
genuinely missed, that is the thing to bring back — not more movement in the
meter.

### Superseded: three arrangements for the compose row

The mini row landed on the meter **spanning the row**, leading edge to the
disc, at the same fifteen segments as the hero. Two other arrangements were
built and rejected on device, and both failures generalise:

- **Tucked beside the disc**, at eight segments, in the slot the keyboard
  toggle vacates. Too narrow to read, and sitting directly under the thumb
  pressing the disc — which is the same complaint that had already moved the
  hero's meter above its own button. **In a bottom row, the trailing end is
  under the hand.**
- **Growing the disc 44 → 64 for a hands-free session**, borrowing the big
  flow's "a session is a bigger commitment" vocabulary without changing
  screens. It read well as a mock-up and janked on device: animating
  `diameter` glides the circle, but the glyph is an SF Symbol at a point size,
  and **a symbol re-rasterises at discrete sizes rather than interpolating** —
  so the ink stepped while the sand around it slid, on top of the replace
  transition and the 1.04 press scale already firing on the same phase change.
  Smooth growth would mean `scaleEffect` on the whole disc, which is a bigger
  change than the signal was worth.

A third was considered and never built: **tapping the small mic expanding into
the big flow, already recording.** Rejected on the argument rather than on
device. Expanding takes the keyboard down and unmounts the editor, so the
words already typed vanish while the next sentence is being spoken and the
transcript appends to text that can no longer be checked — and tearing that
editor down at record time is the exact move behind three of the bugs in this
feature.

## Current State In The Repository

### The screen

[QuickReflectionView.swift](AttentionMirror/Reflection/QuickReflectionView.swift)
is the only app-intercept surface. It is used from three places:

- [ReflectionContainer.swift:44](AttentionMirror/Reflection/ReflectionContainer.swift:44) — the real intercept, iOS and Mac.
- [OnboardingFlow.swift:147](AttentionMirror/Onboarding/OnboardingFlow.swift:147) — the onboarding demo (`surface == onboardingDemo`), where nothing is written.
- [ReflectionPanel.swift:36](AttentionMirrorMac/ReflectionPanel.swift:36) — the Mac hosts the same SwiftUI tree in a non-activating `NSPanel`.

So a gesture added here ships to **three surfaces at once**, including the
first thing a new user ever touches, where the mic permission has not been
granted yet. That constrains the first press (finding 7, risk 4).

The relevant state machine today is derived, not stored
([QuickReflectionView.swift:51](AttentionMirror/Reflection/QuickReflectionView.swift:51)):

```swift
private var isRecording: Bool { recorder.isRecording }
private var showField: Bool { typing || hasText }
private var isMain: Bool { !showField && !isRecording && !transcribing }
```

`isRecording` reads straight off the shared `JournalRecorder`. That is the
first thing hold-to-speak breaks: a hold and a hands-free session are both
"recording", and the footer has to tell them apart.

The mic itself is a plain `Button`
([QuickReflectionView.swift:305](AttentionMirror/Reflection/QuickReflectionView.swift:305)):

```swift
private var heroMic: some View {
    Button { startRecording() } label: {
        Image(systemName: "mic")
            .font(.system(size: 32, weight: .regular))
            .foregroundStyle(Tokens.onChip)
            .frame(width: 104, height: 104)
            .background(Circle().fill(Tokens.chip))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Speak your reason")
}
```

and there is a 44pt twin, `smallMic`
([QuickReflectionView.swift:379](AttentionMirror/Reflection/QuickReflectionView.swift:379)),
that appears in the accessory row once there are words.

The footer swaps wholesale when recording starts
([QuickReflectionView.swift:320](AttentionMirror/Reflection/QuickReflectionView.swift:320)):

```swift
private var footer: some View {
    ActionStack {
        if isRecording {
            recordingControls          // ✕ / ✓ pair, "Listening…"
        } else if transcribing {
            Text("Transcribing…")
        } else {
            accessoryRow               // heroRow (mic lives here) or the small row
            actionButton
        }
    }
    …
}
```

**The mic is inside `accessoryRow`, and `accessoryRow` disappears the moment
`isRecording` becomes true.** For a tap that is fine — the finger is already
gone. For a hold it is a bug in waiting: the control would vanish from under a
finger that is still pressing it, and `DragGesture` semantics on a view that
has been torn out of the hierarchy are not something to bet a flagship
interaction on.

### The recorder

[JournalRecorder.swift](AttentionMirror/Journal/JournalRecorder.swift) is a
`@MainActor @Observable` singleton over `AVAudioRecorder`. Two facts matter:

- `start()` is **synchronous and throwing** ([JournalRecorder.swift:54](AttentionMirror/Journal/JournalRecorder.swift:54)); it configures the session, writes an `.m4a` with `.complete` file protection, enables metering, and disables the idle timer.
- `requestPermission()` is **async** ([JournalRecorder.swift:43](AttentionMirror/Journal/JournalRecorder.swift:43)), and `startRecording()` on the view awaits it every time:

```swift
private func startRecording() {
    fieldFocused = false
    Task {
        guard await recorder.requestPermission() else { return }
        recordingRel = try? recorder.start()
    }
}
```

Even when permission is already granted, that `await` puts at least one runloop
hop between the touch and `isRecording == true`. For a tap nobody notices. For
a hold it means the view cannot trust `recorder.isRecording` to answer "did my
press start a recording", which is precisely the question `onEnded` has to
answer. There is also no synchronous way to ask "do we already have
permission", so the first-ever press cannot distinguish "about to prompt" from
"about to record".

`level()` ([JournalRecorder.swift:86](AttentionMirror/Journal/JournalRecorder.swift:86))
maps `averagePower` from a −50dB floor onto 0…1 and returns 0 when not
recording. Whatever draws the level can lean on it directly; it is already
what `RecordingWave` polls at 20Hz
([QuickReflectionView.swift:678](AttentionMirror/Reflection/QuickReflectionView.swift:678)).

### The design system

[Tokens.swift](AttentionMirror/DesignSystem/Tokens.swift) (0060) is strict:
views name semantic tokens only, no colour literals outside that file. The
relevant ones:

- `Tokens.chip` — sand `#ECE5D8`, **identical in light and dark on purpose**, so the mic disc reads as a lit object at night.
- `Tokens.onChip` — always dark ink, because the chip never darkens.
- `Tokens.textPrimary`, `Tokens.textSecondary`, `Tokens.divider`.
- `Tokens.primaryHeight = 50` — the invariant `ActionStack` exists to protect.

There is **no danger/destructive token, and the intercept has no accent colour
at all** ("No accent colour on this screen — ink + sand carry everything",
[QuickReflectionView.swift:44](AttentionMirror/Reflection/QuickReflectionView.swift:44)).
Any cancel affordance that reaches for red is a new token, a new decision, and
an argument with 0060. Do not.

`ActionStack`/`PrimaryAction`/`SecondaryAction`
([ActionStack.swift](AttentionMirror/DesignSystem/ActionStack.swift)) hold the
"primary capsule lands on identical pixels everywhere" invariant. The
`SecondaryAction(height:)` escape hatch exists for exactly this screen's
"Skip & Open" ghost occupying the primary slot; the hold hint will use the same
trick.

### Gestures already on the screen

The root view carries a simultaneous drag
([QuickReflectionView.swift:81](AttentionMirror/Reflection/QuickReflectionView.swift:81)):

```swift
.simultaneousGesture(
    DragGesture(minimumDistance: 24).onEnded { value in
        if value.translation.height > 40 { fieldFocused = false }
    }
)
```

It is simultaneous, so it will not steal the mic's gesture, but it does claim
**downward** travel as "dismiss the keyboard". That is one reason the cancel
direction should not be down.

### Haptics

The codebase has exactly one haptic call today — the success notification on
save ([QuickReflectionView.swift:502](AttentionMirror/Reflection/QuickReflectionView.swift:502)).
There is no shared haptics helper. Hold-to-speak needs four distinct beats, so
it is worth a tiny wrapper rather than four `#if os(iOS)` blocks scattered
through the view.

### Tests

[ComponentSnapshotTests.swift](AttentionMirrorTests/ComponentSnapshotTests.swift)
renders design-system components to pixel goldens in **both appearances**,
pinned to one simulator runtime, tolerance "per-channel delta ≤ 4, at most
0.05% of pixels". That suite is where the mic's visual states get locked down —
which forces whatever is rendered to be **deterministic**, i.e. with the level
injectable rather than read from a live recorder.

## External Research

**The canonical interaction.** Press and hold the mic, release to send, swipe
left to cancel is the WhatsApp/Telegram grammar, and it is the one users
arrive with
([WhatsApp voice notes walkthrough, Vision Ireland](https://vi.ie/an-introduction-to-whatsapp-voice-notes/)).
Getstream's SwiftUI write-ups describe the same shape and the same three
outcomes, including the swipe-left cancel and the lock-by-swiping-up extension
([Getstream, building WhatsApp-style voice messages](https://getstream.io/blog/ios-async-voice-messaging/),
[Getstream SwiftUI voice recording docs](https://getstream.io/chat/docs/sdk/ios/swiftui/voice-recording/)).
Android's [iRecordView](https://github.com/3llomi/iRecordView) is the same
control distilled to its minimum: hold to record, swipe to cancel.

**The lock exists because holding is tiring.** Every mature implementation
added a lock affordance after shipping hold-only, because a 45-second message
held with a thumb is unpleasant and a dropped finger loses it. Our screen gets
that for free: **the tap path *is* the lock**, and it already exists, is already
discoverable, and already has its own ✕/✓ UI. This is the single biggest
structural advantage we have over the messaging apps, and it is why swipe-up-
to-lock is explicitly out of scope.

**Hold-to-talk is an accessibility hazard.** Apple's guidance is blunt about
it: long presses and complex gestures are hard for many people, prefer the
simplest gesture for common interactions, and always provide an alternative
path to gesture-driven functionality
([HIG, Accessibility](https://developers.apple.com/design/human-interface-guidelines/foundations/accessibility)).
WhatsApp's push-to-talk was reported as a regression by VoiceOver users when it
landed, partly for gesture reasons and partly because the button's label was
confusable with the audio messages in the transcript
([AppleVis discussion](https://www.applevis.com/forum/ios-ipados/whatsapp-voice-messaging-it-accessible)).
Two lessons transfer directly: **keep the tap path as the accessible path**,
and **make the mic's accessibility label unambiguous** rather than re-using the
same phrase the recording state uses.

**SwiftUI mechanics.** `LongPressGesture` reports that a threshold was met but
gives no location, so it cannot drive a swipe-to-cancel on its own
([LongPressGesture docs](https://developer.apple.com/documentation/swiftui/longpressgesture)).
The community solutions land on either `LongPressGesture().sequenced(before:
DragGesture(minimumDistance: 0))` or a bare `DragGesture(minimumDistance: 0)`
whose `onChanged` fires on touch-down. Frameworks like
[SwiftSpeech](https://github.com/Cay-Zhang/SwiftSpeech) wrap the whole
hold-to-record pattern, but they own the recognition pipeline too, which
collides head-on with our file-based `Transcriber` and its long-form
`SpeechAnalyzer` path. Not a fit.

**Transcript-first is now normal.** WhatsApp shipped voice-message transcripts
in 2024 explicitly as an accessibility and convenience feature
([coverage](https://www.socialsamosa.com/news-2/whatsapp-introduces-voice-message-transcripts-enhance-accessibility-7600395)).
Worth noting because our flow is transcript-*only*: we throw the audio away the
moment the text lands (0045). "Release to send" here means "release to
transcribe into the field", not "release to attach an audio clip".

## Key Findings

1. **Decide the mode at release, not at press.** Any design that must know
   "tap or hold" before the finger lifts either drops the first words or adds a
   delay. Recording on touch-down and branching in `onEnded` is strictly
   better, and it makes a mis-timed hold graceful: it becomes a tap, and the
   audio already captured continues into the hands-free session.

2. **`recorder.isRecording` is the wrong state variable for this screen.** It
   cannot distinguish hold from hands-free, and because `startRecording()`
   awaits permission it is not even true synchronously after a press. The view
   needs an explicit `RecordMode` (`.none` / `.hold` / `.handsFree`) as the
   source of truth, with `isRecording` demoted to a device-liveness detail.

3. **The footer currently unmounts the mic when recording starts.** Hold mode
   must keep `heroRow` mounted and the geometry pinned. This is the highest-
   risk change in the whole feature and the one a device test will catch
   immediately if it is wrong.

4. **The header ✕ is a destructive control hiding in plain sight during a
   recording, and it predates this feature.** It runs `closeToMirror()`, which
   discards a live recording and dismisses, with no confirmation and no undo,
   while sitting a thumb-width from the ✓ that keeps the words. During
   `transcribing` it is sharper still: the audio is already gone, the words are
   mid-flight, and pressing ✕ loses a transcript that was seconds from landing.
   It should be hidden whenever `isRecording || transcribing`, in the existing
   hands-free flow as much as the new hold. The footer ✕ remains the discard,
   and it is labelled as one.

5. **The cancel state cannot use colour.** No danger token exists, and the
   intercept is deliberately accent-free. Form (dashed hairline halo, collapsed
   radius, glyph swap to `xmark`) plus copy ("release to cancel") plus a
   selection haptic must carry it. This is a constraint, not a compromise: it
   also survives colour-blindness and dark mode without a second palette.

6. **Tap is the lock.** No swipe-up-to-lock, no lock chip, no third state. If
   your arm gets tired, you already know how to get the hands-free UI: tap
   instead of hold.

7. **The first press of a fresh install must not arm a hold.** Permission is
   requested asynchronously; the system alert steals the touch and the finger
   lifts behind it. With no synchronous permission check, the release handler
   cannot tell "user cancelled a hold" from "user dismissed an alert". Add a
   synchronous `permissionGranted` to `JournalRecorder` and treat an
   ungranted press as the tap path.

8. **No new stored field.** Hold vs tap does not enter the record. `CLAUDE.md`
   is explicit that a model change costs a new `VersionedSchema` in
   `SchemaHistory.swift` plus a migration stage, and that CloudKit-legality
   rules constrain every attribute. A UI gesture is not worth that, and "we
   track reaches, reasons, and times, nothing else" is the standing rule.

9. **Nothing on this screen teaches the gesture** (Ananta, 2026-08-07). No
   coach mark, no first-run hint, no "hold to speak" caption under the mic, and
   therefore no `@AppStorage` key to remember whether it has been shown. The
   control follows the user's behaviour rather than the other way round:
   whichever thing their thumb does is a thing that works, and the two grammars
   were built to be indistinguishable at the moment of the press precisely so
   that neither one needs announcing.

   This is only affordable because of finding 1. A design that decided the mode
   at press time would *have* to teach the gesture, because getting it wrong
   would cost you your words. Here a mistimed hold becomes a tap with its audio
   intact, so being wrong is free, so discovery can be left to happen on its
   own. The instruction-free screen is a consequence of the state machine, not
   a decision layered on top of it.

   The two in-hold strings are a separate matter and they stay: they report
   what the finger is currently doing ("release to cancel" is the state of the
   gesture, not a lesson about it), and one of them guards a destructive
   outcome. See the copy table.

10. **Gestures can end without `onEnded`.** A system gesture takeover, a call,
   or a scene-phase change can strand a live recording. Today
   `discardLiveRecording()` covers the exit paths; hold mode needs a
   backgrounding rule too, and the right one is **treat backgrounding as a
   send, not a cancel** — the words are the whole point of the screen.

## Options And Tradeoffs

### A. When does the recorder start?

```mermaid
flowchart LR
    P[finger down] --> A1["A: start now<br/>decide at release"]
    P --> A2["B: wait 0.5s<br/>then start"]
    P --> A3["C: separate hold pad<br/>next to the tap mic"]
    A1 --> R1["no words lost<br/>a mistimed hold degrades to a tap<br/>needs a synchronous start"]
    A2 --> R2["clean mode split<br/>eats the first words<br/>hold feels laggy"]
    A3 --> R3["no ambiguity at all<br/>two controls on a screen<br/>whose whole style is one control"]
```

| Option | For | Against | Verdict |
| --- | --- | --- | --- |
| **A. Record on touch-down, branch on release** | Zero lost audio; a 0.3s hold gracefully becomes a tap with its audio intact; one control, one gesture recogniser | Needs a synchronous `start()` and a synchronous permission check; a stray brush of the disc opens and closes an audio session | **Recommended** |
| B. Long-press threshold, then start | Textbook; `LongPressGesture` does the timing for you | Loses the first 350ms, which on this screen is usually the verb of the sentence; hold feels dead until the halo appears | No |
| C. Two controls (tap mic + hold pad) | Unambiguous, trivially accessible | The intercept's entire visual argument is one hero object; 0060 fought to get here | No |

The cost of A — an audio session opened and closed by an accidental brush — is
real but cheap. `AVAudioSession` activation is tens of milliseconds, the file
is deleted on cancel, and the sweeper
([JournalRecorder.sweepOrphans](AttentionMirror/Journal/JournalRecorder.swift:31))
already exists for anything that slips through.

### B, C, D — settled or superseded

Three shorter comparisons ran here and none of them survives as an open
question, so only the conclusions are worth keeping.

- **Which direction cancels.** Left, at 72pt, with hysteresis; down was already
  the keyboard-dismiss drag and up was reserved for a lock that tap already
  provides. **Superseded** — cancel is gone entirely.
- **What the halo does.** A level-driven "breath" plus a rotating arc, so
  silence would not read as "stopped listening". **Superseded twice** — the arc
  went first, then the halo itself. A segment meter carries the level now.
- **What "release to send" commits.** Transcribe into the field and leave "Save
  reflection" as the commit, rather than transcribing *and* saving. **Still
  true**, and the reason still holds: an unreviewed transcript should not become
  the permanent reason on its own.

## What Was Built

Four phases, in the order they shipped.

**Phase 1 — recorder honesty.** `JournalRecorder` gains a synchronous
`permissionGranted`, and `start()` becomes `async`, doing every part that
touches audio on a background executor. A `startToken` guard lets a recording
that outlives the press that asked for it tear itself down rather than strand a
live microphone.

**Phase 2 — the component.** `AttentionMirror/Reflection/HoldToSpeakMic.swift`
— intercept-specific, not a design-system primitive, so it lives next to the
screen it serves. It owns the gesture and the three phases and reports out
through closures; the level is drawn elsewhere, which is why the disc takes no
level at all. `diameter` makes the 104pt hero and the 44pt accessory mic the
same control.

**Phase 3 — the screen.** An explicit `RecordMode` replaces state derived from
`recorder.isRecording`, which cannot tell a hold from a hands-free session. The
layout contract: nothing that is not the recording may move, mount, unmount or
be disabled while one is running.

**Phase 4 — subtraction.** Everything the device passes removed: the middle
waveform, cancel, the ✕/✓ pair, the compose bar's waveform, and every string
shown while recording. No teaching phase was ever built — the main state gains
nothing, no hint, no caption, no counter.

**Phase 5 — the meter.** The halo, after about eight attempts, and the elapsed
clock with it. `RecordingTrace` replaced both, in both flows.

### The state machine

```mermaid
stateDiagram-v2
    [*] --> Main
    Main --> Pressing: touch down<br/>haptic, then async start()
    Pressing --> Main: start refused<br/>(no permission, or the mic said no)
    Pressing --> HandsFree: released, held < 0.5s
    Pressing --> Transcribing: released, held >= 0.5s
    Pressing --> HandsFree: recording outlived the press<br/>(alert stole the touch)
    Pressing --> Transcribing: app backgrounded
    HandsFree --> Transcribing: pressed again
    HandsFree --> Transcribing: app backgrounded
    Transcribing --> Words: transcript non-empty
    Transcribing --> Main: transcript empty
    Words --> [*]: Save reflection
```

Note the asymmetry that makes it safe: **every path out keeps the words.**
There is no discard at all from a gesture. Leaving the screen mid-recording is
the only thing that drops one, and that is a deliberate exit.

### The release decision

```mermaid
flowchart TD
    E["onEnded(elapsed)"] --> S{still holding?}
    S -- no --> N["no-op<br/>(already resolved, or never armed)"]
    S -- yes --> T{"elapsed < 0.5s?"}
    T -- yes --> H["leave the recording running<br/>mode = .handsFree<br/>disc becomes a stop button"]
    T -- no --> V["await the in-flight start,<br/>then stop and transcribe<br/>soft haptic, mode = .none"]
```

The await is not incidental. On a cold first press the microphone can take
longer to open than a short hold lasts, and resolving without waiting would
stop a recording that had not started and throw the words away.

### The hold, end to end

```mermaid
sequenceDiagram
    participant U as Thumb
    participant M as HoldToSpeakMic
    participant Q as QuickReflectionView
    participant R as JournalRecorder
    participant T as Transcriber

    U->>M: touch down
    M->>Q: onPressBegan()
    Q->>Q: mode = .hold (paints now)
    Q-->>U: rigid haptic
    Q->>R: await start() — off the main thread
    Note over Q,R: dots while it opens; ~1s, mostly setActive
    R-->>Q: relPath
    Q-->>U: light haptic — the mic is live now
    loop 30 Hz while recording
        Q->>R: level()
        R-->>Q: 0…1
        Q-->>U: the meter moves
    end
    U->>M: release
    M->>Q: onPressEnded(elapsed: 3.2)
    Q->>R: stop()
    Q->>T: transcribe(url)
    T-->>Q: "because I'm avoiding the email"
    Q->>Q: draft = text, usedVoice = true
    Q->>Q: delete the audio file (0045)
```

### The layout contract, and the screen emptying out

Recording clears the screen of everything that is not the recording, in **both**
modes: the guided icon, the keyboard toggle, the "Skip & Open" ghost, and the
header ✕ all go.

The header ✕ is worth its own note, because hiding it was not tidiness. It runs
`closeToMirror()`, which discards a live recording and dismisses, with no
confirmation, a thumb-width from the thing that keeps the words. During
`transcribing` it is sharper still: the audio is already gone, the words are
mid-flight, and pressing it drops a transcript that was about to land. Hiding
it while the mic is open removes a destructive near-miss rather than a feature,
and nobody is trapped — leaving the screen still works, and it comes back the
moment the recording ends.

```mermaid
flowchart LR
    subgraph Main
      A0["header ✕"]
      A1["guided (44)"] --- A2["MIC (104)"] --- A3["keyboard (44)"]
      A4["Skip & Open (50pt slot)"]
    end
    subgraph Recording
      B0["header ✕<br/>opacity 0"]
      B1["guided (44)<br/>opacity 0"] --- B2["MIC (104)<br/>same centre,<br/>meter above"] --- B3["keyboard (44)<br/>opacity 0"]
      B4["empty (50pt slot)"]
    end
    Main -->|hold or tap| Recording
```

Rules, and each one is a bug that happened:

- Flankers use `.opacity(0)`, **never** `if` — removing them from the hierarchy
  re-centres the `HStack` and slides the disc out from under the thumb.
- The field is never unmounted or `.disabled` during a recording. Both resign a
  focused `TextEditor`, which drops the keyboard, which clears `typing`, which
  clears `showField` — and the whole row collapses back to the hero mic
  mid-recording.
- Entering a recording never touches focus either, for the same chain of
  consequences.
- The primary slot keeps `Tokens.primaryHeight` in every state, so nothing
  below the mic reflows.
- The disc keeps its size in every phase. Growing it for a hands-free session
  was built and reverted: the frame animates, but the glyph inside is a symbol
  at a point size, and symbols re-rasterise at discrete sizes rather than
  interpolating.

The rule underneath all five: **a recording is a state of the button, not a
state of the screen.**

### Two mics, one control

The same component at two sizes, in two places that need different things from
it. Same gesture, same thresholds, same outcomes.

| | **Hero** (no words yet) | **Compose bar** (keyboard up or words present) |
| --- | --- | --- |
| Where | 104pt disc, alone on the screen | 44pt disc at the end of the accessory row |
| The middle | the meter, above the disc | stays as the typed words |
| The row | flankers fade out | flankers fade out |
| Held | `mic` → `mic.fill` | `mic` → `arrow.up`, pointing where the words go |
| Hands free | `mic` → `stop` | `mic` → `stop` |
| The primary slot | empty, height held | Save stays put, disabled and dimmed |
| The meter | above the disc | spans the row, leading edge to the disc |

Two things are load-bearing:

- **The mic keeps its position in the parent `HStack` in every branch**, so its
  place in the ViewBuilder tuple never changes and the gesture is never rebuilt
  under the finger. Whatever else the row shows takes `maxWidth: .infinity`, so
  the disc stays pinned to the trailing edge on the exact pixels it occupied at
  rest.
- **The level has to clear a thumb, in both places.** On the hero it sits
  above the disc; in the compose row it spans the row rather than tucking
  beside it. Both were moved there after the first placement turned out to be
  underneath the hand making the sound.

An earlier version of this row had a ✕ cancel anchor, a state line, a compact
waveform and, briefly, an elapsed clock in it. All four went — see the
superseded sections above, and the copy section below.

### Copy

House style, and no em dashes in user-facing strings:

| State | Copy |
| --- | --- |
| **Main** | **nothing. The screen does not mention the gesture, ever** |
| Mic opening, either mode | `.` → `..` → `...` (`WarmingDots`) |
| Recording, either mode | **nothing** |
| Transcribing | `Transcribing…` |

The main state is untouched: no hint, no caption, no counter, no one-time
anything. Hold and tap are both correct, so there is nothing to warn anyone
about in advance and no wrong first move to prevent.

**And nothing while recording either**, in the end. There were state lines —
`Release to send` on the hero, `Listening…` in the compose bar — and they went
with the waveforms. The disc's glyph and the meter already say what is
happening; a line of words underneath was a second telling of one fact. An
elapsed clock in the compose row lasted a little longer and went the same
way.

The dots are the exception, and the test they pass is the one worth
remembering: they say something the disc **cannot** — that the microphone is
not open yet, so words spoken now are not being captured. Information, not
decoration. Sentence case, `.amCaption` in `Tokens.textSecondary`.

### Haptics

Three beats, staggered across the second or so it takes to open a microphone,
because that wait cannot be removed and other apps cover the same wait the same
way:

| Beat | iOS generator |
| --- | --- |
| the press lands | `UIImpactFeedbackGenerator(style: .rigid)` |
| the microphone is actually live | `UIImpactFeedbackGenerator(style: .light)` |
| release to send, or press to stop | `UIImpactFeedbackGenerator(style: .soft)` |
| words saved | `UINotificationFeedbackGenerator(.success)` |

The second is the one that earns its place: lighter than the press, because it
confirms rather than announces, and it is the only signal that says "I can hear
you now" to someone who is looking at the mic rather than the screen.

Generators are prepared when the screen appears, not on the press they serve,
and they are **kept** rather than made per call — `prepare()` warms the instance
it is called on, so a fresh generator each time throws that warm-up away. They
live behind a `Haptics` enum with no-op Mac bodies, so the views carry no `#if`.

### Accessibility

- The mic is not a `Button` (a `Button` and a `DragGesture` fight over the same
  touch), so it carries `.accessibilityAddTraits(.isButton)` and its label
  explicitly.
- **VoiceOver activation runs the tap path**, which is a complete flow on its
  own: the disc becomes a stop button and activating it again finishes. Custom
  drag gestures are invisible to VoiceOver, so hold must never be the only way
  to do anything, and it is not.
- Label the control for what activating it does, not for the gesture:
  `"Record your reason"`. **No hint** — any hint would have to describe the
  hold, which VoiceOver cannot perform, and a wrong hint is worse than none.
- Everything that is not the recording is hidden three ways while one is
  running (`.opacity(0)`, `.allowsHitTesting(false)`, `.accessibilityHidden`).
  Invisible is not enough: a stray thumb can still hit a transparent control
  and VoiceOver will still offer it.
- Reduce Motion: the meter renders flat and its 30 Hz ticker does not run at
  all.
- Respect the "Hold Duration" accessibility setting implicitly by keeping the
  tap threshold generous (0.5s) and never requiring a *minimum* hold to
  succeed — a short hold degrades into hands-free rather than failing.
- Dynamic Type: the disc and glyph are deliberately pinned point sizes (0060
  sanctions the hero mic as an exception), so nothing in the control reflows.

## The Code

Deleted from this document rather than left to rot. It held pre-build sketches
of `JournalRecorder`, the component, the halo and the header, and every one of
them drifted from what shipped — a wrong sketch beside working code is a trap
for whoever reads the sketch first.

The real thing, and it carries the reasoning inline:

- [HoldToSpeakMic.swift](AttentionMirror/Reflection/HoldToSpeakMic.swift) — the
  gesture and the three phases.
- `RecordingTrace`, at the foot of `QuickReflectionView.swift` — the meter, its
  tuned constants, and why each one is what it is.
- [JournalRecorder.swift](AttentionMirror/Journal/JournalRecorder.swift) — the
  async `start()`, the `startToken` guard, and the comments recording which
  optimisations are forbidden and why.
- [QuickReflectionView.swift](AttentionMirror/Reflection/QuickReflectionView.swift)
  — `RecordMode`, the layout contract, the emptied screen.
- [Haptics.swift](AttentionMirror/DesignSystem/Haptics.swift) — three impact
  beats and the success notification. **No new tokens**: every halo token added
  along the way was deleted with the halos.

## What Bit, And What Is Still Open

The risks this document opened with were mostly the wrong ones. What actually
went wrong, in the order it was found, is worth more than the guesses:

1. **The layout reflex.** Three separate bugs, all the same shape: something
   moved, unmounted or disabled itself because "a recording is happening". The
   disc slid out from under the thumb; the focused field was swapped out; the
   compose row collapsed to the hero. Answered by one rule — **a recording is a
   state of the button, not a state of the screen.**

2. **Trying to make the microphone ready before it was asked for.** Three
   attempts, three different casualties: the user's music (setting a category
   on a live session takes the audio route immediately), the main thread
   (activating a session on `.task` froze the screen it had just appeared on),
   and the first press (a free-floating warm racing `start()` left the session
   ambient with a recorder on it). All removed. Opening a microphone costs
   about a second, `setActive` owns ~968ms of it, and nothing in this app can
   shorten that.

3. **Feedback waiting on something.** Twice. Once behind a blocked main thread,
   once behind a cached permission answer that had not landed. Answered by a
   second rule — **nothing gates the haptic**, not a framework call, not a
   permission read, not a cached one.

4. **Softness is a foreign material here.** Around eight halos, none of which
   worked. The first diagnosis was colour — on a warm off-white ground
   anything darker than paper reads as dirt — and it was true without being
   the answer. The answer is that this app is flat fills and hard edges, so
   opacity and blur are weak in it whatever colour they are made of. A
   hard-edged segment meter landed immediately.

5. **Guards naming a specific state instead of the general one.** `isHolding`
   where `isRecording` was meant, `!isRecording` where "stop first" was meant.
   Found in review, after two recording modes made the distinction matter.

6. **A mock-up fed a sine lies about motion.** The segment meter was smooth in
   the browser and juddered on a phone, because a real meter spikes on every
   consonant and a synthetic one does not. Asymmetric smoothing and a
   fractional lit edge fixed it. Feed the next motion mock-up something noisy.

**Still open**

- **`AVAudioSession` interruptions are unhandled, here and everywhere in the
  app.** A call mid-recording kills capture and the screen goes on showing a
  live recording over a dead recorder. Out of scope; worth its own pass.
- **`permissionGranted` is read on the main actor in the press path.** Warmed
  at screen-appear, so it is a narrow race rather than a stall, but caching the
  answer would close it properly.
- **The accessibility passes have never been run.** See the validation
  checklist.
- **The hold is undiscoverable by design.** Nothing teaches it, and the first
  press of a fresh install always falls to the tap path because permission is
  not granted yet. Accepted: everything hold does, tap already does. If it
  turns out to be genuinely undiscoverable rather than merely undiscovered, the
  answer is a better affordance on the disc, not a sentence.

## Implementation Checklist

All of it shipped. Items describing things that were later removed have been
deleted rather than left ticked — a checklist is a description of the code, and
"built the cancel anchor" is no longer true of anything.

**The recorder**

- [x] `JournalRecorder.permissionGranted`, synchronous, iOS + macOS branches.
- [x] `start()` is `async` and does the session, the recorder and `record()` on a background executor. Nothing that touches audio may run before a finger is down, and nothing may be moved earlier — every attempt took someone's audio, froze the main thread, or raced.
- [x] `startToken` guards the landing: anything that ends, cancels or supersedes a recording bumps it, and a start arriving stale stops itself and deletes its file.
- [x] `record()`'s return value is checked; a refusal used to look exactly like success.
- [x] `release()` stops a live recording before deactivating, with `.notifyOthersOnDeactivation` so interrupted audio resumes.
- [x] 16 kHz mono and the `.record` category — this audio is transcribed and deleted, and nothing here ever plays.
- [x] A `Haptics` enum with no-op macOS bodies, keeping its generators so `prepare()` warms the instance that actually fires. The selection and warning beats went with cancel; nothing warms a generator that cannot fire.

**The component**

- [x] `AttentionMirror/Reflection/HoldToSpeakMic.swift`: `diameter`, `glyphSize`, `phase`, `isWarming`, `heldGlyph`, and three callbacks. It takes no level: the meter is a separate view, so the disc has nothing to animate on.
- [x] `DragGesture(minimumDistance: 0)` so `onChanged` fires on touch down — that first change *is* the press, which is what lets the recorder start before any threshold is met.
- [x] A three-state `phase`, because one `isHolding` flag cannot describe a hands-free session living on the same control.
- [x] `RecordingTrace`: fifteen segments lighting from the centre outward, tapering to a dot at each end, unlit bars circular at `chartMuted`'s weight. Asymmetric smoothing and a fractional lit edge, neither of which the mock-up revealed a need for.
- [x] Its 30 Hz ticker runs only while `active`, so it costs nothing outside a recording, and Reduce Motion switches it off entirely.
- [x] Explicit accessibility: element, `.isButton`, label, `.accessibilityAction` running the tap path. **No hint** — any hint would describe the hold, which VoiceOver cannot perform.
- [x] `.contentTransition(.symbolEffect(.replace))` on the glyph, because mic-becoming-stop is the clearest moment in the flow.

**The screen**

- [x] `RecordMode` replaces state derived from `recorder.isRecording`.
- [x] Both mics are the same component, at 104/32 and 44/18.
- [x] Flankers fade with `.opacity(0)`, never `if`. The guided placeholder re-asserts `.accessibilityHidden(true)` outside the helper, or the helper's outer `false` would un-hide an inert control.
- [x] Nothing unmounts, disables or refocuses the field during a recording. Three separate bugs came from that reflex.
- [x] The header ✕ hides whenever `isRecording || transcribing` — three ways, because invisible is not enough.
- [x] The primary slot keeps `Tokens.primaryHeight` in every state.
- [x] Every gesture resolution awaits the in-flight start before touching the file, or a cold first press loses its words.
- [x] `scenePhase != .active` ends a recording in **both** modes, or a hands-free session survives backgrounding with the mic open and the phone unable to sleep.
- [x] Swipe-to-dismiss ignores drags starting inside the field, so selecting your own words does not take the keyboard away.

**Copy and tests**

- [x] Nothing written on screen while recording; dots only while the mic is opening.
- [x] Snapshot goldens, light and dark: `hold-mic-rest`, `hold-mic-holding`, `hold-mic-hands-free`, `hold-mic-small-holding` (pinned to the numbers the compose bar actually passes, not the component defaults), and `recording-meter`, which is where the taper and the round ends are locked down.
- [x] No reduce-motion golden — `\.accessibilityReduceMotion` is a read-only environment key, so forcing it would mean a test-only override on the component. It stays on the accessibility checklist below.

**Explicitly out of scope**

- [x] No instructional copy on the main state. No hint, no caption, no coach mark, no counter.
- [x] No cancel, in either flow.
- [x] No swipe-up-to-lock. Tap is the lock.
- [x] No new `Reach` field, no `SchemaV4`, no migration stage.
- [x] No danger or accent colour token.
- [x] No change to `WebReflectionView` (text only by design, and parked for launch by 0066 besides).

## Validation Checklist

Written against what shipped, not what was designed. Several rounds of device
testing removed cancel, both waveforms, the ✕/✓ pair and every recording
string, so an earlier version of this list asked for things that no longer
exist.

**On device (the simulator cannot answer most of these)**

- [x] Hold, speak, release: the transcript lands in the field and "Save reflection" is the primary action.
- [x] Hold and release in well under 0.5s: the recording keeps running, the disc becomes a stop button, and the words spoken *during the tap* survive into the transcript.
- [x] Tap, speak, tap again: the same, without ever holding.
- [x] The mic disc does not move between idle and recording, in either mode. Check with a thumb still down.
- [x] Nothing below the mic reflows when a recording begins.
- [x] Compose bar (keyboard up): the typed words stay on screen, the keyboard stays up, and nothing moves.
- [x] The first press of the app responds immediately, even though the microphone takes about a second to open.
- [x] Music playing when the intercept opens keeps playing, and is only interrupted when a recording actually starts.
- [x] The meter tracks the voice closely enough to feel connected to it, moves on a normal speaking voice rather than a raised one, and is clear of the thumb in both placements.
- [ ] Leave the app mid-recording, in **both** modes: the recording ends, the phone can sleep again, and interrupted audio resumes.
- [ ] Fresh install: the first press raises the mic permission alert, and granting lands in the hands-free state rather than a stuck hold.
- [ ] Mac: press-drag-release with a trackpad records and finishes; no haptics; the panel does not activate the app.

**Accessibility** — none of these have been run

- [ ] VoiceOver: the mic reads as a button with a clear label, activating it starts recording, activating it again finishes.
- [ ] VoiceOver mid-recording: swiping never lands on the hidden header ✕ or the hidden flankers.
- [ ] Reduce Motion: the meter renders flat and its ticker does not run; nothing else animates.
- [ ] Increase Contrast and the night palette: the meter's lit and unlit segments stay distinguishable.
- [ ] Accessibility Dynamic Type: the disc does not move and nothing below it reflows.
- [ ] Switch Control / AssistiveTouch: a whole reflection can be completed without ever holding anything.

**Automated**

- [x] `ComponentSnapshotTests` passes in both appearances; five mic cases, ten files.
- [x] Full suite green (365), and the Mac target builds.
- [x] `MigrationTests` and `StoredValueTests` untouched — proof no schema change or persisted vocabulary crept in.
- [x] No new `Reach` attribute, no new `VersionedSchema`, no colour literal outside `Tokens.swift`.

## References

**Repo**

- [QuickReflectionView.swift](AttentionMirror/Reflection/QuickReflectionView.swift) — the screen, the mic, the recording controls, the root drag gesture
- [JournalRecorder.swift](AttentionMirror/Journal/JournalRecorder.swift) — capture, metering, orphan sweep
- [Transcriber.swift](AttentionMirror/Journal/Transcriber.swift) — on-device transcription, `SpeechAnalyzer` and the legacy fallback
- [Tokens.swift](AttentionMirror/DesignSystem/Tokens.swift) — the palette and the layout invariants
- [ActionStack.swift](AttentionMirror/DesignSystem/ActionStack.swift) — the primary-slot invariant and the `height:` escape hatch
- [ComponentSnapshotTests.swift](AttentionMirrorTests/ComponentSnapshotTests.swift) — the pixel-golden harness
- [ReflectionPanel.swift](AttentionMirrorMac/ReflectionPanel.swift) — the Mac host
- [OnboardingFlow.swift:147](AttentionMirror/Onboarding/OnboardingFlow.swift:147) — the demo intercept
- `docs/explorations/0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md` — why there is no accent on this screen
- `docs/explorations/0045_[_]_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md` — why the audio is thrown away once transcribed
- `docs/explorations/0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md` — the per-device latch rule this feature deliberately sidesteps

**External**

- [Building WhatsApp-Style Voice Messages With Swift (Getstream)](https://getstream.io/blog/ios-async-voice-messaging/)
- [Voice Recording, Stream SwiftUI Chat docs](https://getstream.io/chat/docs/sdk/ios/swiftui/voice-recording/)
- [How To Create a SwiftUI Voice Recording and Messaging App (Amos Gyamfi)](https://medium.com/@amosgyamfi/how-to-create-a-swiftui-voice-recording-and-messaging-app-45fdc4e7ae14)
- [iRecordView — hold to record, swipe to cancel](https://github.com/3llomi/iRecordView)
- [SwiftSpeech](https://github.com/Cay-Zhang/SwiftSpeech) — considered and rejected (owns the recognition pipeline)
- [LongPressGesture (Apple)](https://developer.apple.com/documentation/swiftui/longpressgesture) — reports the threshold, not the location
- [`minimumPressDuration` (Apple)](https://developer.apple.com/documentation/uikit/uilongpressgesturerecognizer/minimumpressduration) — the 0.5s default the tap threshold is pinned to
- [Handling long-press gestures (Apple)](https://developer.apple.com/documentation/uikit/handling-long-press-gestures)
- [Human Interface Guidelines: Accessibility (Apple)](https://developers.apple.com/design/human-interface-guidelines/foundations/accessibility) — prefer the simplest gesture, always offer an alternative
- [WhatsApp voice messaging and VoiceOver (AppleVis)](https://www.applevis.com/forum/ios-ipados/whatsapp-voice-messaging-it-accessible) — the labelling and gesture regression
- [An Introduction to WhatsApp Voice Notes (Vision Ireland)](https://vi.ie/an-introduction-to-whatsapp-voice-notes/) — the canonical hold/release/swipe grammar
- [WhatsApp voice message transcripts](https://www.socialsamosa.com/news-2/whatsapp-introduces-voice-message-transcripts-enhance-accessibility-7600395)
