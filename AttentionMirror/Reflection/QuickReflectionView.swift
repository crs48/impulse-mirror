import SwiftUI
import SwiftData
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// The quick reflection (prototype): one question, one free-text answer, and out.
/// No chat, no dialogue tree, no probes — the conversational surface
/// (`ReflectionChatView`) is kept behind `ReflectionExperience` for later. Still a
/// capture layer over the same record: the typed/spoken reason lands on the eager
/// `Attempt` (`reasonLabel` + on-device `canonicalKey` so the mirror still buckets)
/// and, when there are words, a `JournalEntry` so they persist.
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

    // Audio: record → (✓) transcribe into the field, or (✕) discard untranscribed.
    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var transcribing = false
    @State private var keptAudioRel: String?     // the kept recording, linked to the JournalEntry
    @State private var keptAudioDuration: Double = 0

    @State private var loggedAttempt: Attempt?
    @State private var journaled = false
    @State private var started = false
    @State private var dismissed = false
    @State private var typing = false     // keyboard raised via the toggle / tap (vs. the audio-first main)
    @State private var saved = false      // words saved → the "reached N times / open" confirmation
    @State private var reachCountToday = 0

    // Provenance of the words, for later analysis (typed vs spoken vs mixed).
    @State private var usedKeyboard = false
    @State private var usedVoice = false
    @State private var ignoreNextDraftChange = false   // the programmatic transcription edit

    // No accent colour — ink + sand carry everything (style spec).
    private static let ink = Color(hex: 0x1D1D1F)
    private static let sand = Color(hex: 0xECE5D8)                  // mic disc, check disc
    private static let screenBG = Color(hex: 0xFBFAF7)             // warm off-white, all states
    private static let secondaryLabel = Color(hex: 0x3C3C43, opacity: 0.55)  // wordmark, "Listening…"
    private static let tertiaryLabel = Color(hex: 0x3C3C43, opacity: 0.45)   // starter pills, placeholder
    private static let cursor = Color(hex: 0x1D1D1F, opacity: 0.60)
    private static let gutter: CGFloat = 16   // side margin (Claude-style; lines the ✕ up with the status bar)

    private var isDemo: Bool { surface == "onboardingDemo" }
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasText: Bool { !trimmed.isEmpty }
    private var isRecording: Bool { recorder.isRecording }
    // Audio-first: the hero mic owns the screen until you type, speak, or have words.
    private var showField: Bool { typing || hasText }
    private var isMain: Bool { !showField && !isRecording && !transcribing }

    private var inputMethod: String {
        switch (usedVoice, usedKeyboard) {
        case (true, true):  return InputMethod.mixed
        case (true, false): return InputMethod.spoken
        default:            return InputMethod.typed   // keyboard, or a starter-only entry
        }
    }

    var body: some View {
        ZStack {
            Self.screenBG.ignoresSafeArea()   // flat warm off-white, all intercept states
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
        .tint(Self.ink)                       // no accent; cursor tinted on the field itself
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
        // real edits (typing, or tapping a starter) mark the keyboard as used.
        .onChange(of: draft) { _, _ in
            if ignoreNextDraftChange { ignoreNextDraftChange = false }
            else { usedKeyboard = true }
        }
        .task { start() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.portrait")
                .font(.system(size: 12, weight: .regular))
            Text("Attention Mirror")
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(Self.secondaryLabel)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) {
            Button { closeToMirror() } label: {
                // interactive:false → the flat resting glass. The .interactive() "lift"
                // is what casts the pronounced drop shadow that read as a dark halo on
                // the flat off-white background.
                GlassControl(shape: Circle(), interactive: false) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Self.ink)
                        .frame(width: 44, height: 44)   // bigger, Claude-style glass circle
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close and go to Attention Mirror")
        }
        .padding(.horizontal, Self.gutter)
        .padding(.top, 8)
    }

    // MARK: Question (fixed at top)

    private var promptBlock: some View {
        Text("Why are you reaching for \(target.displayName)?")
            .font(.system(size: 25, weight: .semibold))
            .tracking(-0.4)
            .lineSpacing(3)                       // ~1.35 line-height at 25pt
            .foregroundStyle(Self.ink.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)   // hug the gutter, wrap at it
            .padding(.horizontal, Self.gutter)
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
                .font(.system(size: 25, weight: .semibold))
                .tracking(-0.4)
                .lineSpacing(3)
                .foregroundStyle(Self.ink.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.gutter)
                .padding(.top, 34)

            Spacer(minLength: 0)

            VStack(spacing: 14) {
                Button { openTarget() } label: {
                    Text("Open \(target.displayName)")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Capsule().fill(Self.ink))
                }
                .buttonStyle(.plain)

                Button { seeMirror() } label: {
                    Text("or see your mirror instead")
                        .font(.system(size: 16))
                        .foregroundStyle(Self.secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Self.gutter)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
            .font(.system(size: 21))
            .lineSpacing(6)                       // ~1.5 line-height at 21pt
            .foregroundStyle(Self.ink)
            .tint(Self.cursor)                    // cursor: ink 60%
            .scrollContentBackground(.hidden)     // drop the editor's default fill
            .scrollDismissesKeyboard(.interactively)
            .focused($fieldFocused)
            .disabled(isRecording || transcribing)
            // TextEditor insets its text ~5pt; nudge so it lines up with the 28pt gutter.
            .padding(.horizontal, Self.gutter - 5)   // TextEditor insets text ~5pt
            .padding(.top, 6)
            .padding(.bottom, 12)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("say it however it comes out")
                        .font(.system(size: 21))
                        .foregroundStyle(Self.tertiaryLabel)
                        .padding(.leading, Self.gutter)
                        .padding(.top, 14)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private var hero: some View {
        Group {
            if isRecording {
                RecordingWave(color: Self.ink, active: !reduceMotion)
                    .frame(maxWidth: 260)
                    .transition(.opacity)
            } else if transcribing {
                ProgressView()
                    .tint(Self.ink)
                    .transition(.opacity)
            } else if isMain {
                heroMic
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: isMain)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isRecording)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: transcribing)
    }

    private var heroMic: some View {
        Button { startRecording() } label: {
            Image(systemName: "mic")
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(Self.ink)
                .frame(width: 104, height: 104)
                .background(Circle().fill(Self.sand))   // flat fill, no shadow
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Speak your reason")
    }

    // MARK: Footer — recording controls, or the accessory row + action

    private var footer: some View {
        VStack(spacing: 16) {
            if isRecording {
                recordingControls
            } else if transcribing {
                Text("Transcribing…")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Self.secondaryLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                accessoryRow
                actionButton
            }
        }
        .padding(.horizontal, Self.gutter)
        .padding(.bottom, 10)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isRecording)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: transcribing)
    }

    /// Under the action: the keyboard toggle (when the words are down) and the small
    /// mic — the always-there "speak instead", pinned right. On the bare main screen
    /// it's just the centered keyboard toggle (the hero mic owns speaking).
    @ViewBuilder
    private var accessoryRow: some View {
        if isMain {
            keyboardToggle
                .frame(maxWidth: .infinity)   // centered above the Skip action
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
                .font(.system(size: 22))
                .foregroundStyle(Self.secondaryLabel)   // muted at rest, so it doesn't rival the mic
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Type instead")
    }

    private var smallMic: some View {
        Button { startRecording() } label: {
            Image(systemName: "mic")
                .font(.system(size: 18))
                .foregroundStyle(Self.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Self.sand))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Record your reason")
    }

    private var recordingControls: some View {
        VStack(spacing: 16) {
            Text("Listening…")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Self.secondaryLabel)
            HStack(spacing: 44) {
                Button { cancelRecording() } label: {
                    GlassControl(shape: Circle(), interactive: false) {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Self.ink)
                            .frame(width: 56, height: 56)   // match the check button in the pair
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Discard recording")

                Button { confirmRecording() } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Self.ink)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Self.sand))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use recording")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var actionButton: some View {
        Button { if showField { save() } else { skipAndOpen() } } label: {
            Group {
                if showField {
                    // Committed to writing (keyboard raised) or already have words: the
                    // full solid ink capsule. Both text AND style switch once — on the
                    // keyboard tap — and stay put through typing (no dim→solid shift on
                    // the first keystroke); it's just disabled until there are words.
                    Text("Save reflection")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Capsule().fill(Self.ink))
                } else {
                    // Ghost in the audio-first main state: 16pt regular, muted grey.
                    Text("Skip & Open \(target.displayName)")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Self.secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
            }
            .id(showField)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: showField)
        }
        .buttonStyle(.plain)
        .disabled(isRecording || transcribing || (showField && !hasText))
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
        logAttemptEagerly()
        // No auto-focus: the reflection lands calmer without the keyboard animating
        // up over the intercept. The field, a starter pill, or the mic each raise it.
    }

    /// Log the reach the moment the screen shows — an intercept counts even if the
    /// user taps nothing (locks the phone, swipes home). resolve() upgrades this row.
    private func logAttemptEagerly() {
        guard !isDemo, loggedAttempt == nil else { return }
        let a = Attempt(target: target, reasonId: nil, reasonLabel: nil, canonicalKey: nil,
                        outcome: Outcome.attempted, startedAt: startedAt,
                        secondsToDecide: 0, surface: surface)
        ctx.insert(a); loggedAttempt = a
        try? ctx.save()
    }

    /// Upsert the single Attempt: outcome, the words (reason + on-device canonical
    /// tag), and decide-time. Writes the words once as a JournalEntry too.
    private func resolve(outcome: String) {
        guard !isDemo else { return }
        let label = hasText ? trimmed : nil
        let key = label.map(CanonicalTagger.tag)
        let a: Attempt
        if let existing = loggedAttempt { a = existing }
        else {
            a = Attempt(target: target, reasonId: nil, reasonLabel: label, canonicalKey: key,
                        outcome: outcome, startedAt: startedAt,
                        secondsToDecide: Date().timeIntervalSince(startedAt), surface: surface)
            ctx.insert(a); loggedAttempt = a
        }
        a.outcome = outcome
        a.reasonLabel = label
        a.canonicalKey = key
        a.secondsToDecide = Date().timeIntervalSince(startedAt)

        if !journaled, let label {
            journaled = true
            let entry = JournalEntry(kind: keptAudioRel == nil ? "text" : "audio",
                                     fileRelPath: keptAudioRel,
                                     transcript: label,
                                     durationSec: keptAudioDuration,
                                     isSensitive: target.isSensitive,
                                     inputMethod: inputMethod,
                                     attemptId: a.id)
            ctx.insert(entry)
        }
        try? ctx.save()
    }

    /// Skip (no words): straight to the app, nothing saved.
    private func skipAndOpen() {
        discardLiveRecording()
        openTarget()
    }

    /// Save (has words): persist the reflection, then show the confirmation — reached-
    /// count + an explicit choice to open the app or go to the mirror. No auto-open.
    private func save() {
        guard hasText, !saved else { return }
        discardLiveRecording()
        resolve(outcome: Outcome.attempted)          // the words; not a confirmed open yet
        reachCountToday = countReachesToday()
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { saved = true }
    }

    /// Reaches for this app today (this one included), for the confirmation line.
    private func countReachesToday() -> Int {
        let dayStart = Calendar.current.startOfDay(for: Date())
        let tid = target.id
        let d = FetchDescriptor<Attempt>(predicate: #Predicate {
            $0.target?.id == tid && $0.startedAt >= dayStart
        })
        return ((try? ctx.fetch(d)) ?? []).filter(\.isCountedReach).count
    }

    /// Continue to the app (upgrading the outcome to a confirmed open where we can).
    private func openTarget() {
        if !isDemo {
            RetriggerGuard.stamp(target.id)
            if target.canDeepLink, let url = URL(string: target.urlScheme) {
                resolve(outcome: Outcome.opened)
                DeepLinkEcho.stamp(target.id)   // the re-fire we cause is this same reach (0035)
                openURL(url) { _ in finish() }
                return
            }
            #if os(macOS)
            resolve(outcome: Outcome.opened)   // reactive on Mac: the app is already frontmost
            finish()
            return
            #endif
            // iOS custom app with no scheme: we can't launch it, so this isn't a
            // confirmed open — save the words as an unconfirmed attempt and close.
            resolve(outcome: Outcome.attempted)
            finish()
            return
        }
        finish()
    }

    /// "See your mirror instead": don't open the app — land on *this* app's mirror.
    /// Route first, then close; the home screen pushes the mirror once the cover drops.
    private func seeMirror() {
        MirrorRouter.shared.show(target.id)
        closeToMirror()
    }

    /// The header ✕: back out to Attention Mirror's own view. A deliberate non-open,
    /// so it records an unconfirmed attempt (the put-down) unless already opened.
    private func closeToMirror() {
        discardLiveRecording()
        if loggedAttempt?.outcome != Outcome.opened { resolve(outcome: Outcome.attempted) }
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
        let duration = recorder.stop()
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
                keptAudioRel = rel
                keptAudioDuration = duration
                // Leave the keyboard down — the transcript shows under the prompt and
                // the words are already captured; no need to jump into editing.
            } else {
                // Nothing usable came back — drop the audio rather than keep a silent file.
                try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
            }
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
        .animation(.linear(duration: 0.06), value: levels)
        .onReceive(timer) { _ in
            guard active else { return }
            var next = levels
            next.removeFirst()
            next.append(JournalRecorder.shared.level())
            levels = next
        }
    }
}
