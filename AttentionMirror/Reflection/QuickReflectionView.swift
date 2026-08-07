import SwiftUI
import SwiftData
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// The quick reflection: one question, one free-text (or spoken) answer, and out —
/// the sole app-intercept surface. A capture layer over the record: the interception
/// `Reach` is logged when the screen shows, and the words (if any) land on its
/// `reflection` field — one home, no separate journal row (0045).
struct QuickReflectionView: View {
    let target: Target
    let startedAt: Date
    var surface: String = "appIntent"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    // Audio: record → (✓) transcribe into the field, or (✕) discard. Once transcribed,
    // the audio file is thrown away — only the text is kept (0045).
    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var transcribing = false

    @State private var loggedReach: Reach?
    @State private var started = false
    @State private var dismissed = false
    @State private var typing = false     // keyboard raised via the toggle / tap (vs. the audio-first main)
    @State private var saved = false      // words saved → the "reached N times / open" confirmation
    @State private var openFailed = false // the scheme opened nothing; say so rather than vanish
    @State private var reachCountToday = 0

    // Provenance of the words, for later analysis (typed vs spoken vs mixed).
    @State private var usedKeyboard = false
    @State private var usedVoice = false
    @State private var ignoreNextDraftChange = false   // the programmatic transcription edit

    // No accent colour on this screen — ink + sand carry everything (style
    // spec). The palette itself lives in Tokens (0060); this view names only
    // semantic tokens.

    private var isDemo: Bool { surface == Surface.onboardingDemo.rawValue }
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasText: Bool { !trimmed.isEmpty }
    private var isRecording: Bool { recorder.isRecording }
    // Audio-first: the hero mic owns the screen until you type, speak, or have words.
    private var showField: Bool { typing || hasText }
    private var isMain: Bool { !showField && !isRecording && !transcribing }

    private var inputMethod: String {
        switch (usedVoice, usedKeyboard) {
        case (true, true):  return InputMethod.mixed.rawValue
        case (true, false): return InputMethod.spoken.rawValue
        default:            return InputMethod.typed.rawValue   // keyboard-only
        }
    }

    var body: some View {
        ZStack {
            Tokens.surface.ignoresSafeArea()   // flat warm off-white, all intercept states
            VStack(alignment: .leading, spacing: 0) {
                header
                if saved {
                    savedConfirmation
                } else {
                    promptBlock
                    middle
                    footer
                }
            }
        }
        .tint(Tokens.textPrimary)                       // no accent; cursor tinted on the field itself
        // Swipe down anywhere to dismiss the keyboard. Simultaneous so it rides
        // alongside taps on the field / pills / buttons rather than blocking them.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                if value.translation.height > 40 { fieldFocused = false }
            }
        )
        // Keyboard down with nothing typed → fall back to the audio-first hero.
        .onChange(of: fieldFocused) { _, focused in
            if !focused { typing = false }
        }
        // Track keyboard use for provenance. Transcription edits the draft
        // programmatically and flags themselves via `ignoreNextDraftChange`, so only
        // real typing edits mark the keyboard as used.
        .onChange(of: draft) { _, _ in
            if ignoreNextDraftChange { ignoreNextDraftChange = false }
            else { usedKeyboard = true }
        }
        // 0067 — one success on commit, one light tap when the mic opens or
        // closes. Not gated by Reduce Motion: that setting is about visual
        // movement, not touch.
        .sensoryFeedback(Motion.Feedback.committed, trigger: saved)
        .sensoryFeedback(Motion.Feedback.toggled, trigger: isRecording)
        .task { start() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.portrait")
                // Pinned: a glyph sized to the wordmark beside it, not text.
                .font(.system(size: 12, weight: .regular))
            Text("Attention Mirror")
                .font(.amCaption.weight(.semibold))
        }
        .foregroundStyle(Tokens.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) {
            Button { closeToMirror() } label: {
                // interactive:false → the flat resting glass. The .interactive() "lift"
                // is what casts the pronounced drop shadow that read as a dark halo on
                // the flat off-white background.
                GlassControl(shape: Circle(), interactive: false) {
                    Image(systemName: "xmark")
                        // Pinned: a glyph inside a fixed 44pt glass circle.
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Tokens.textPrimary)
                        .frame(width: 44, height: 44)   // bigger, Claude-style glass circle
                }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Close and go to Attention Mirror")
        }
        .padding(.horizontal, Tokens.gutter)
        .padding(.top, 8)
    }

    // MARK: Question (fixed at top)

    private var promptBlock: some View {
        Text("Why are you reaching for \(target.displayName)?")
            .font(.amHeadline)
            .tracking(-0.4)
            .lineSpacing(3)
            .foregroundStyle(Tokens.textPrimary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)   // hug the gutter, wrap at it
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, 34)
    }

    // MARK: Post-save confirmation (replaces the prompt + editor once saved)

    private var reachHeadline: String {
        let n = reachCountToday
        return "You've reached for \(target.displayName) \(n) time\(n == 1 ? "" : "s") today."
    }

    private var savedConfirmation: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(reachHeadline)
                .font(.amHeadline)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(reachCountToday)))
                .motion(Motion.response, value: reachCountToday)
                .tracking(-0.4)
                .lineSpacing(3)
                .foregroundStyle(Tokens.textPrimary.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, 34)

            Spacer(minLength: 0)

            // ActionStack owns the invariant: secondary above primary, so the
            // ink capsule lands on the exact same pixels here as "Save
            // reflection" did on the screen before.
            ActionStack {
                SecondaryAction("See your \(target.displayName) mirror") { seeMirror() }
                if openFailed { openFailedNote } else {
                    PrimaryAction("Open \(target.displayName)") { openTarget() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Shown in the primary slot once a scheme has failed to open anything.
    ///
    /// It takes the blame, because a stale scheme is our fault essentially every
    /// time, and it says the words are safe, because that is the thing a person
    /// would actually worry about at this moment. The mirror link above it and
    /// the header's close button remain the ways out; nothing traps anyone here.
    private var openFailedNote: some View {
        // "Your reflection is saved" only when there is one: on a wordless
        // skip the reassurance would be about something that does not exist.
        Text(loggedReach?.reflection == nil
             ? "We couldn't open \(target.displayName)."
             : "We couldn't open \(target.displayName). Your reflection is saved.")
            .font(.amBody)
            .foregroundStyle(Tokens.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .frame(minHeight: Tokens.primaryHeight)
            .accessibilityAddTraits(.isStaticText)
    }

    // MARK: The flexible middle — answer scroll (with words) or the centered hero

    private var middle: some View {
        Group {
            if showField && !isRecording && !transcribing {
                answerScroll
            } else {
                // Color.clear keeps this region filling the slack even when `hero` is
                // empty, so the screen runs full height rather than collapsing.
                ZStack {
                    Color.clear
                    hero
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The transcript / typed answer. A TextEditor (not a TextField-in-ScrollView):
    /// an editable field fills the scroll view and eats the drag, so it never scrolls.
    /// TextEditor scrolls its own content, so a long reflection fills the space down to
    /// the controls and scrolls to reveal all of it.
    private var answerScroll: some View {
        TextEditor(text: $draft)
            .font(.amBody)
            .lineSpacing(6)
            .foregroundStyle(Tokens.textPrimary)
            .tint(Tokens.cursor)                    // cursor: ink 60%
            .scrollContentBackground(.hidden)     // drop the editor's default fill
            .scrollDismissesKeyboard(.interactively)
            .focused($fieldFocused)
            .disabled(isRecording || transcribing)
            // TextEditor insets its text ~5pt; nudge so it lines up with the 28pt gutter.
            .padding(.horizontal, Tokens.gutter - 5)   // TextEditor insets text ~5pt
            .padding(.top, 6)
            .padding(.bottom, 12)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("say it however it comes out")
                        .font(.amBody)
                        .foregroundStyle(Tokens.textTertiary)
                        .padding(.leading, Tokens.gutter)
                        .padding(.top, 14)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private var hero: some View {
        Group {
            if isRecording {
                RecordingWave(color: Tokens.textPrimary, active: !reduceMotion)
                    .frame(maxWidth: 260)
                    .transition(.opacity)
            } else if transcribing {
                TranscribingPlaceholder()
                    .transition(.opacity)
            }
            // The main state's mic and its two flanking options are NOT here:
            // they live in the footer, at thumb height. The middle stays empty
            // so the prompt has room to breathe above them.
        }
        .motion(Motion.response, value: isMain)
        .motion(Motion.response, value: isRecording)
        .motion(Motion.response, value: transcribing)
    }

    /// The three ways in: guided on the left, speak in the middle, type on
    /// the right. Bottom-aligned so the two 44pt targets sit against the mic
    /// disc's lower edge rather than at its centre.
    ///
    /// It sits in the FOOTER, not the middle: every way into a reflection
    /// should be reachable without shifting your grip, and the intercept
    /// fires one-handed by definition. The mic used to float in the centre of
    /// the screen with the keyboard stranded below it.
    private var heroRow: some View {
        HStack(alignment: .bottom, spacing: 32) {
            guidedPlaceholder
            heroMic
            keyboardToggle
        }
    }

    /// A LOOK-ONLY third option (2026-08-02), for the guided flow that does
    /// not exist yet. It is here to answer one question before the flow is
    /// built: does a third affordance crowd this screen or sit fine?
    ///
    /// Deliberately an Image, not a Button: a control that does nothing when
    /// tapped is worse than an obviously inert one, and VoiceOver should not
    /// offer it. Styled exactly like the keyboard toggle, because a dimmed
    /// or faded placeholder would feel lighter than the real thing and give
    /// the wrong answer to the question it exists to ask.
    ///
    /// Delete this, or give it a real destination, once that is decided.
    private var guidedPlaceholder: some View {
        Image(systemName: "text.bubble")
            .font(.system(size: 22))
            .foregroundStyle(Tokens.textSecondary)
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
    }

    private var heroMic: some View {
        Button { startRecording() } label: {
            Image(systemName: "mic")
                // Pinned: the hero glyph inside a fixed 104pt disc.
                .font(.system(size: 32, weight: .regular))
                // 0067 — .bounce is the platform's verb for "that registered".
                // On the Image, not the Button: the effect does not reach
                // through a wrapping view.
                .symbolEffect(.bounce, value: isRecording)
                .foregroundStyle(Tokens.onChip)
                .frame(width: 104, height: 104)
                .background(Circle().fill(Tokens.chip))   // flat fill, no shadow
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Speak your reason")
    }

    // MARK: Footer — recording controls, or the accessory row + action

    private var footer: some View {
        ActionStack {
            if isRecording {
                recordingControls
            } else if transcribing {
                Text("Transcribing…")
                    .font(.amLabel)
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                accessoryRow
                actionButton
            }
        }
        .motion(Motion.response, value: isRecording)
        .motion(Motion.response, value: transcribing)
        // The mic lives here now, so the main-to-typing swap is a footer
        // change and has to animate here rather than in `hero`. Attached to
        // the ActionStack rather than a leaf on purpose: the thing that
        // animates IS the swap of its whole content, and the subtree is three
        // controls deep.
        .motion(Motion.response, value: isMain)
    }

    /// Above the action. On the bare main screen this is the whole choice of
    /// ways in (`heroRow`, mic included) sitting at thumb height. Once there
    /// are words, it shrinks to the keyboard toggle and the small mic — the
    /// always-there "speak instead" — pinned right.
    @ViewBuilder
    private var accessoryRow: some View {
        if isMain {
            heroRow
                .frame(maxWidth: .infinity)
                // Lifts the row off the Skip action (ActionStack's own 16 plus
                // this). Padding here rather than a wider ActionStack spacing:
                // the stack's whole job is keeping the primary button on the
                // same pixels everywhere, so the slack goes above it.
                .padding(.bottom, Tokens.Space.l)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        } else {
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                if !fieldFocused { keyboardToggle }   // raise the keyboard again when it's down
                smallMic
            }
        }
    }

    private var keyboardToggle: some View {
        Button { raiseKeyboard() } label: {
            Image(systemName: "keyboard")
                // Pinned: a glyph inside the fixed 44pt tap target below.
                .font(.system(size: 22))
                .foregroundStyle(Tokens.textSecondary)   // muted at rest, so it doesn't rival the mic
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Type instead")
    }

    private var smallMic: some View {
        Button { startRecording() } label: {
            Image(systemName: "mic")
                // Pinned: a glyph inside the fixed 44pt sand disc below.
                .font(.system(size: 18))
                .foregroundStyle(Tokens.onChip)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Tokens.chip))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Record your reason")
    }

    private var recordingControls: some View {
        VStack(spacing: 16) {
            Text("Listening…")
                .font(.amLabel)
                .foregroundStyle(Tokens.textSecondary)
            HStack(spacing: 44) {
                Button { cancelRecording() } label: {
                    GlassControl(shape: Circle(), interactive: false) {
                        Image(systemName: "xmark")
                            // Pinned: a glyph inside the fixed 56pt disc below.
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Tokens.textPrimary)
                            .frame(width: 56, height: 56)   // match the check button in the pair
                    }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Discard recording")

                Button { confirmRecording() } label: {
                    Image(systemName: "checkmark")
                        // Pinned: a glyph inside the fixed 56pt disc below.
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Tokens.onChip)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Tokens.chip))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Use recording")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var actionButton: some View {
        Group {
            if showField {
                // Keyboard raised (or words already present): the full solid ink
                // capsule, always enabled — no dimmed/disabled in-between. Tapping
                // it commits whatever's there, even nothing, and shows the
                // reached-count confirmation with the mirror option.
                PrimaryAction("Save reflection") { save() }
            } else {
                // Audio-first main state: the Skip ghost, muted grey. It occupies
                // the primary slot (it morphs into Save in place), so it keeps
                // that slot's height. Tapping opens the app straight away.
                SecondaryAction("Skip & Open \(target.displayName)",
                                      height: Tokens.primaryHeight) { skipAndOpen() }
            }
        }
        .id("\(showField)-\(openFailed)")
        .transition(.opacity)
        .motion(Motion.response, value: showField)
        .disabled(isRecording || transcribing)
    }

    // MARK: Actions

    /// The keyboard toggle / tapping the words: reveal the field, then focus it. The
    /// field is inserted this update, so focus on the next runloop when its responder
    /// exists (setting focus on a not-yet-mounted field is dropped).
    private func raiseKeyboard() {
        typing = true
        DispatchQueue.main.async { fieldFocused = true }
    }

    private func start() {
        guard !started else { return }
        started = true
        logInterception()
        // No auto-focus: the reflection lands calmer without the keyboard animating
        // up over the intercept. The keyboard toggle or the mic each raise it.
    }

    /// Log the interception the moment the screen shows — a reach counts even if the
    /// user taps nothing (locks the phone, swipes home). The reach is the whole
    /// record; what happens after is deliberately not tracked (0054).
    private func logInterception() {
        guard !isDemo, loggedReach == nil else { return }
        let r = Reach(target: target, at: startedAt, surface: surface,
                      intercepted: true)
        ctx.insert(r); loggedReach = r
        try? ctx.save()
    }

    /// Write the words onto the reach. Idempotent; never touches the reach's
    /// identity. Reflection text lives here and nowhere else (0045).
    private func saveContent() {
        guard !isDemo, let r = loggedReach else { return }
        let label = hasText ? trimmed : nil
        r.reflection = label
        r.inputMethod = label == nil ? nil : inputMethod
        try? ctx.save()
    }

    /// Skip (no words): straight to the app, nothing written.
    private func skipAndOpen() {
        discardLiveRecording()
        openTarget()
    }

    /// Commit the reflection (with words or without) and show the confirmation —
    /// reached-count + an explicit choice to open the app or go to the mirror. No
    /// auto-open. `saveContent` no-ops the text when the field is empty, so an empty
    /// tap still lands on the confirmation.
    private func save() {
        guard !saved else { return }
        discardLiveRecording()
        saveContent()
        reachCountToday = countReachesToday()
        // 0067 — the haptic is declarative now (.sensoryFeedback on `saved`,
        // in `body`), so it fires on every platform path and needs no #if.
        withAnimation(reduceMotion ? nil : Motion.transition) { saved = true }
    }

    /// Reaches for this app today (this one included), for the confirmation line.
    private func countReachesToday() -> Int {
        let dayStart = Calendar.current.startOfDay(for: Date())
        let tid = target.id
        let d = FetchDescriptor<Reach>(predicate: #Predicate {
            $0.target?.id == tid && $0.at >= dayStart
        })
        return MirrorStats.reaches((try? ctx.fetch(d)) ?? []).count
    }

    /// Continue to the app. Deep-linking makes the OS re-fire the automation; the
    /// armed re-trigger window swallows that echo so this same reach isn't
    /// re-prompted or double-counted (0044/0054).
    ///
    /// 0061 — the completion's Bool used to be discarded (`{ _ in finish() }`).
    /// A scheme that no longer opens anything is invisible without it: iOS shows
    /// no alert of its own when `openURL` finds no handler, so the user pressed
    /// a button and *nothing happened at all*. Now the failure both lands in the
    /// ledger and stays on screen as a sentence.
    private func openTarget() {
        guard !isDemo else { finish(); return }
        saveContent()
        RetriggerGuard.stamp(target.id)   // so the echo re-fire slides through silently
        guard target.canDeepLink, let url = URL(string: target.urlScheme) else {
            // No scheme (or the Mac): nothing to launch, and nothing failed —
            // we never attempted it, so this is not a `targetOpenFailed`. The
            // reach stands on its own (0054: whether it opened is not tracked).
            finish()
            return
        }
        launch(url) { opened in
            guard opened else {
                // The app is on the device's side of this record: `app:` is
                // written to the local ledger only, never transmitted.
                FailureLog.shared.record(.targetOpenFailed,
                                         app: AppCode(displayName: target.displayName))
                // Deliberately NOT finish(). Dismissing after a failed open
                // drops the user somewhere with no explanation, which is the
                // confusion this whole path exists to fix.
                //
                // And deliberately landing on the confirmation screen: the
                // failure note renders in ITS primary slot, so from "Skip &
                // Open" — where the user is still on the entry screen, which
                // has no slot for it — a failed open used to visibly do
                // nothing at all (found by 0061's device check, 2026-08-06).
                // Routing to the confirmation is one failure UI for both
                // paths, with the mirror link and the close button as exits.
                reachCountToday = countReachesToday()
                withAnimation(reduceMotion ? nil : Motion.transition) {
                    saved = true
                    openFailed = true
                }
                return
            }
            finish()
        }
    }

    /// One launcher, two kinds of claim. A custom scheme goes through the
    /// ordinary `openURL`. An `https` entry is a **universal link** (0061 late
    /// addition, 2026-08-06: Grok ships no scheme at all — its IPA declares
    /// only an associated domain), and those must go through
    /// `.universalLinksOnly`: a plain open of `https://grok.com` with the app
    /// missing would bounce to Safari and report *success*, which both
    /// strands the user on a website they did not ask for and silences the
    /// `targetOpenFailed` hook. With the option set, iOS opens the URL only by
    /// handing it to the installed app that claims the domain; otherwise the
    /// completion is `false` and the failure path above runs, same as a dead
    /// scheme.
    private func launch(_ url: URL, completion: @escaping (Bool) -> Void) {
        guard url.scheme == "https" || url.scheme == "http" else {
            openURL(url) { completion($0) }
            return
        }
        #if canImport(UIKit)
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) {
            completion($0)
        }
        #else
        // The Mac compiles this file too (the canImport at the top wraps only
        // the import). Same contract via AppKit: open only into the app that
        // claims the domain, report failure otherwise.
        let config = NSWorkspace.OpenConfiguration()
        config.requiresUniversalLinks = true
        NSWorkspace.shared.open(url, configuration: config) { _, error in
            DispatchQueue.main.async { completion(error == nil) }
        }
        #endif
    }

    /// "See your … mirror": don't open the app — land on *this* app's mirror.
    /// Route first, then close; the home screen pushes the mirror once the cover drops.
    private func seeMirror() {
        MirrorRouter.shared.show(target.id)
        closeToMirror()
    }

    /// The header ✕ / put-down: keep the words, don't open. Arm the window so if
    /// they slip into the app moments later anyway, it reads as this same reach
    /// rather than re-prompting.
    private func closeToMirror() {
        discardLiveRecording()
        saveContent()
        RetriggerGuard.stamp(target.id)
        finish()
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        onFinish()
    }

    // MARK: Recording

    private func startRecording() {
        fieldFocused = false
        Task {
            guard await recorder.requestPermission() else { return }
            recordingRel = try? recorder.start()
        }
    }

    private func cancelRecording() {
        _ = recorder.stop()
        deleteRecordingFile()
        recordingRel = nil
    }

    /// Stop, then transcribe the file into the field (never on cancel).
    private func confirmRecording() {
        _ = recorder.stop()
        guard let rel = recordingRel else { return }
        recordingRel = nil
        transcribing = true
        Task {
            let text = await Transcriber.transcribe(JournalRecorder.url(forRelPath: rel))
            transcribing = false
            if let text, !text.isEmpty {
                ignoreNextDraftChange = true   // this draft edit is transcription, not typing
                draft = draft.isEmpty ? text : "\(draft) \(text)"
                usedVoice = true
                // Leave the keyboard down — the transcript shows under the prompt and
                // the words are already captured; no need to jump into editing.
            }
            // Once transcribed (or if nothing came back), the audio has served its
            // purpose — we keep only the text (0045), so drop the file either way.
            try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
        }
    }

    /// If a recording is still live when the user leaves, stop and discard it —
    /// leaving mid-record shouldn't strand a mic session or a stray file.
    private func discardLiveRecording() {
        guard isRecording else { return }
        _ = recorder.stop()
        deleteRecordingFile()
        recordingRel = nil
    }

    private func deleteRecordingFile() {
        if let rel = recordingRel {
            try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
        }
    }
}

/// The shape the transcript is about to occupy (0067), in place of a spinner.
///
/// A spinner conveys no advancement — every second looks like the last — which
/// is why people read spinner-loaded screens as slower than content-loaded ones
/// at identical real latency. The user has just spoken; the honest answer is
/// their words arriving, not a wheel. `Transcriber.transcribe` returns one
/// finished `String?` rather than a stream, so the true progressive version
/// would need it restructured into an `AsyncStream`; until then these bars at
/// least reserve the layout so the text lands in place instead of shoving the
/// screen around.
private struct TranscribingPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            bar(widthFraction: 0.92)
            bar(widthFraction: 0.78)
            bar(widthFraction: 0.44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.gutter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Transcribing your words")
    }

    private func bar(widthFraction: CGFloat) -> some View {
        GeometryReader { geo in
            Capsule()
                .fill(Tokens.divider)
                .frame(width: geo.size.width * widthFraction, height: 12)
        }
        .frame(height: 12)
    }
}

/// A dictation-style waveform driven by the live mic level (0035-era style): bars
/// roll in from the right at the current input level, so it reacts to the voice —
/// tall and dark when you speak, faint short marks in the quiet gaps. Freezes to a
/// resting shape under Reduce Motion.
private struct RecordingWave: View {
    var color: Color
    var active: Bool
    private static let count = 42

    @State private var levels: [CGFloat]
    private let timer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    init(color: Color, active: Bool) {
        self.color = color
        self.active = active
        // A gentle resting ripple so it isn't a dead flat line before sound arrives.
        _levels = State(initialValue: (0..<Self.count).map { 0.05 + 0.04 * abs(sin(Double($0) * 0.7)) })
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(levels.indices, id: \.self) { i in
                let lvl = levels[i]
                Capsule()
                    .fill(color.opacity(lvl < 0.1 ? 0.3 : 0.9))   // quiet reads as faint marks
                    .frame(width: 2.5, height: 4 + lvl * 30)
            }
        }
        .frame(height: 36)
        .animation(Motion.live, value: levels)
        .onReceive(timer) { _ in
            guard active else { return }
            var next = levels
            next.removeFirst()
            next.append(JournalRecorder.shared.level())
            levels = next
        }
    }
}
