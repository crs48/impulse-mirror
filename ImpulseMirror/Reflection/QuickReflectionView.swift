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
    /// Which face this screen wears (0078). `.afterClosing` branches these
    /// members and no others (grep `reflectionMode` before trusting this
    /// list): the prompt, the guided script, the confirmation headline and
    /// primary, the action slot's skip suppression (both idle and recording
    /// branches), and `closeToMirror`'s open-side cooldown stamp, which is
    /// suppressed because there is no live reach to shield after a close.
    /// The mic, keyboard, drawer, and save/commit machinery are mode-blind.
    var reflectionMode: ReflectionMode = .beforeOpening
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    // Audio: record, then transcribe into the field. Once transcribed, the
    // audio file is thrown away — only the text is kept (0045). There is no
    // discard: 0068 removed cancel from both flows, so a recording only ever
    // resolves one way.
    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var transcribing = false
    @State private var mode: RecordMode = .none
    /// The in-flight `recorder.start()`. A release can outrun it, so every
    /// resolution awaits this before deciding what to do with the file.
    @State private var startTask: Task<Void, Never>?
    /// Whether a finger is still on the mic. A recording can outlive the press
    /// that asked for it — the permission alert steals the touch, and a slow
    /// start can simply outlast a short hold — and a hold with nobody holding
    /// it would never resolve.
    @State private var fingerDown = false
    /// Where the answer field is, so the swipe-to-dismiss gesture can leave
    /// drags that belong to it alone.
    @State private var fieldRect: CGRect = .zero
    /// A recording came back with no words in it. Said out loud, briefly,
    /// because silence is the one outcome the screen cannot show by itself.
    @State private var nothingHeard = false
    @State private var noticeTask: Task<Void, Never>?

    @State private var loggedReach: Reach?
    @State private var started = false
    @State private var dismissed = false
    @State private var typing = false     // keyboard raised via the toggle / tap (vs. the audio-first main)
    @State private var saved = false      // words saved → the "reached N times / open" confirmation
    @State private var openFailed = false // the scheme opened nothing; say so rather than vanish
    @State private var reachCountToday = 0

    // Provenance of the words, for later analysis (typed vs spoken vs buttons vs mixed).
    @State private var usedKeyboard = false
    @State private var usedVoice = false
    @State private var usedGuided = false
    @State private var ignoreNextDraftChange = false   // the programmatic transcription / guided edit

    /// The guided drawer's state, or nil when it is closed (0071). A form,
    /// not a latch: it is thrown away with the screen and never persisted.
    @State private var guided: GuidedAnswers?

    // No accent colour on this screen — ink + sand carry everything (style
    // spec). The palette itself lives in Tokens (0060); this view names only
    // semantic tokens.

    /// Which grammar is on screen (0068). `recorder.isRecording` cannot answer
    /// this: a hold and a hands-free session both have the mic open, and they
    /// resolve differently: a hold ends when the finger lifts, a hands-free
    /// session when the button is pressed again. `recorder.isRecording` is
    /// demoted to a device-liveness detail, asked only when we need to know
    /// whether hardware is running.
    private enum RecordMode { case none, hold, handsFree }

    /// Named so the dismiss gesture and the field's measured frame agree on a
    /// origin; `.local` would mean two different things to the two of them.
    private static let space = "intercept"

    /// The answer field's frame, published upward so the root gesture can tell
    /// a drag over the words from a drag over the rest of the screen.
    private struct FieldRectKey: PreferenceKey {
        static let defaultValue: CGRect = .zero
        static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
            let next = nextValue()
            if next != .zero { value = next }
        }
    }

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasText: Bool { !trimmed.isEmpty }
    private var isRecording: Bool { mode != .none }
    private var isHolding: Bool { mode == .hold }
    /// Held, but the recorder has not landed yet. Opening a microphone is slow
    /// enough to see, so the screen says so rather than implying it is already
    /// listening.
    private var micWarming: Bool { isRecording && recordingRel == nil }
    private var micPhase: HoldToSpeakMic.Phase {
        switch mode {
        case .none:      return .idle
        case .hold:      return .holding
        case .handsFree: return .handsFree
        }
    }
    /// The whole "the screen is busy capturing words" condition, named once so
    /// the header and the footer cannot drift apart.
    private var micIsOpen: Bool { isRecording || transcribing }
    // Audio-first: the hero mic owns the screen until you type, speak, or have words.
    //
    // `guided != nil` joins the list (0071) so the empty field is on screen
    // from the drawer's first question rather than the hero mic. The drawer
    // types into that field, and a keyboard with no visible document is a
    // keyboard you cannot tell is working.
    private var showField: Bool { typing || hasText || guided != nil }
    private var isMain: Bool { !showField && !isRecording && !transcribing }

    /// Provenance of the words. `buttons` is the narrow case: the drawer
    /// composed the whole sentence and nothing else touched it. The moment a
    /// keyboard or a microphone contributes, it is `mixed` — they made it
    /// theirs, and that is the difference the weekly review's quote card
    /// reads (0071).
    private var inputMethod: String {
        InputMethod.resolve(voice: usedVoice, keyboard: usedKeyboard, guided: usedGuided).rawValue
    }

    /// How far out of focus the intercept goes while the drawer is up.
    ///
    /// Zero under Reduce Transparency, which is the accessibility setting that
    /// governs exactly this: a blurred backdrop is unreadable to some people
    /// and nauseating to others. Those users get the flat ink wash below
    /// instead, which separates the drawer just as well without softening
    /// anything.
    private var backdropBlur: CGFloat {
        guided != nil && !reduceTransparency ? 14 : 0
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
            // The backdrop, while the drawer is up (0071, Ananta). Applied to
            // the content and not to the ground beneath it, so the warm fill
            // stays flat and only the words and controls soften.
            //
            // It has one real cost, and it is worth knowing before anyone
            // tunes the radius: the field behind the drawer is where the
            // sentence assembles a clause at a time, and this is what puts it
            // out of focus. If that reads wrong on a phone, `backdropBlur` is
            // the one number to take back to zero.
            .blur(radius: backdropBlur)
            // Nothing behind a backdrop is tappable. Without this the header's
            // ✕ is still live under a blur that says it is not, and brushing
            // it mid-flow leaves the screen with no confirmation.
            .allowsHitTesting(guided == nil)
            .accessibilityHidden(guided != nil)
            .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: guided == nil)
            // A flat ink wash on top of the blur. Two jobs: it gives the
            // drawer's white a darker ground to sit against, and it is the
            // WHOLE backdrop under Reduce Transparency, where the blur above
            // is zero. Deeper in that case, because it is then doing the work
            // alone.
            .overlay {
                if guided != nil {
                    Tokens.textPrimary
                        .opacity(reduceTransparency ? 0.24 : 0.06)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            // The drawer rides ON TOP of the whole screen rather than inside
            // `middle` or `footer` (0071). Both of those carry recorded ways
            // to break — swapping `middle` unmounts a focused `TextEditor`
            // and drops the keyboard, rebuilding `heroRow` tears the mic out
            // from under a finger holding it — and an overlay restructures
            // neither. It is also simply what it is: a keyboard covering the
            // bottom of a screen that is otherwise untouched.
            .overlay(alignment: .bottom) {
                if let answers = guided {
                    GuidedDrawer(appName: target.displayName,
                                 answers: answers,
                                 onChoose: chooseGuided,
                                 onBack: backGuided,
                                 onDismiss: closeGuided)
                        .transition(.move(edge: .bottom))
                }
            }
        }
        .tint(Tokens.textPrimary)                       // no accent; cursor tinted on the field itself
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(FieldRectKey.self) { fieldRect = $0 }
        // Swipe down to dismiss the keyboard — but not over the answer itself.
        //
        // This used to be "anywhere", and anywhere included the field: dragging
        // to select your own words moved the keyboard out from under you
        // mid-selection. The field has its own dismissal already, the
        // interactive one that follows your finger
        // (`scrollDismissesKeyboard`), so the only thing the blanket version
        // added there was a way to lose the keyboard while trying to do
        // something else. Everywhere above and below it still works.
        //
        // Simultaneous so it rides alongside taps on pills and buttons rather
        // than blocking them.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .named(Self.space))
                .onEnded { value in
                    guard !fieldRect.contains(value.startLocation) else { return }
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
        // Leaving the app mid-recording ends it, in EITHER mode. For a hold
        // the touch goes with the app, so `onEnded` may never fire; for a
        // hands-free session there is no finger to lift and nothing else would
        // ever stop it — the microphone stayed open, the idle timer stayed
        // disabled so the phone would not sleep, and whatever audio we
        // interrupted stayed silenced. Guarding on `isHolding` alone left that
        // whole second case running.
        //
        // Treated as a release-to-send rather than a discard: this screen
        // exists to collect the words, and the ones already spoken are real.
        // `.inactive` counts — Control Center and the app switcher both end a
        // gesture without ending the app.
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active, isRecording else { return }
            // Logged because this is the other way a recording can end with
            // nothing to show for it and nothing to read afterwards. The app
            // settling into the foreground can deliver an `.inactive` a moment
            // after the intercept appears, and a press caught by that looks
            // exactly like a press that failed.
            Log.interception.error("mic ended by scene phase: \(String(describing: phase), privacy: .public)")
            confirmRecording()
        }
        .task { start() }
        // The save net (0078): a reflection can be REPLACED from outside —
        // a close-question tap while this screen is up swaps the cover's
        // item — and an item swap runs none of this screen's exits. Words
        // already typed are real; write them on the way out. Spoken words
        // are the honest limitation: an in-flight recording or transcription
        // cannot be rescued into a dying view, so the hardware is stopped,
        // the mode neutralized (a still-warming start reads it and cleans
        // itself up instead of installing an ownerless recording), and the
        // recorder released rather than left claimed. `willPresent`
        // suppresses close-question banners while a reflection is up, which
        // keeps this window rare. Inert on every ordinary exit (`finish`
        // sets `dismissed` first).
        .onDisappear {
            guard !dismissed else { return }
            mode = .none
            discardLiveRecording()
            saveContent()
            recorder.release()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            // The real mark, at last — `rectangle.portrait` was the stand-in
            // for it. Pinned: art sized to the wordmark beside it, not text,
            // so it does not grow with Dynamic Type and unbalance the pair.
            MirrorMark(height: 14)
            Text("Impulse Mirror")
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
            .buttonStyle(.plain)
            .accessibilityLabel("Close and go to Impulse Mirror")
            // Gone while the mic is open, in BOTH modes and through the
            // transcription gap (0068). It leaves the screen with no
            // confirmation, so while a recording is running it is a way to
            // throw away words you just spoke by brushing the top of the
            // screen — and during `transcribing` it drops a transcript that is
            // already in flight. Nothing is lost by waiting: every recording
            // resolves on its own, back to a state where this is live again.
            //
            // Hidden three ways, because invisible is not enough: a stray thumb
            // could still hit it, and VoiceOver would still offer it.
            .opacity(micIsOpen ? 0 : 1)
            .allowsHitTesting(!micIsOpen)
            .accessibilityHidden(micIsOpen)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: micIsOpen)
        }
        .padding(.horizontal, Tokens.gutter)
        .padding(.top, 8)
    }

    // MARK: Question (fixed at top)

    private var promptBlock: some View {
        Text(reflectionMode == .afterClosing
             ? "You just left \(target.displayName). What did you notice?"
             : "What impulse brought you to \(target.displayName) right now?")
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
        // The session question's confirmation never counts (0078 review): the
        // close row itself is uncounted, and a session that straddles
        // midnight would read "0 times today" on the very screen confirming
        // the reflection. Say what happened instead — and only what happened:
        // an empty save reaches this screen too, and it saved nothing.
        if reflectionMode == .afterClosing {
            return loggedReach?.reflection == nil
                ? "All done."
                : "Saved to your \(target.displayName) mirror."
        }
        let n = reachCountToday
        return "You've reached for \(target.displayName) \(n) time\(n == 1 ? "" : "s") today."
    }

    private var savedConfirmation: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(reachHeadline)
                .font(.amHeadline)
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
                if reflectionMode == .afterClosing {
                    // They just left the app, on purpose. The one thing this
                    // slot must never do here is reopen it (0078).
                    PrimaryAction("Done") { finish() }
                } else if openFailed { openFailedNote } else {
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

    /// **No recording state may swap the field out.** Unmounting a focused
    /// `TextEditor` resigns first responder, which drops the keyboard, which
    /// clears `typing`, which clears `showField` — and the whole row you were
    /// recording in collapses back to the hero mic. The hands-free session used
    /// to be excused from this because it put a waveform here; it does not any
    /// more, so nothing is excused. The words simply stay on screen.
    private var middle: some View {
        Group {
            if showField && !transcribing {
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
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: FieldRectKey.self,
                                           value: geo.frame(in: .named(Self.space)))
                }
            )
            .font(.amBody)
            .lineSpacing(6)
            .foregroundStyle(Tokens.textPrimary)
            .tint(Tokens.cursor)                    // cursor: ink 60%
            .scrollContentBackground(.hidden)     // drop the editor's default fill
            .scrollDismissesKeyboard(.interactively)
            .focused($fieldFocused)
            // `.disabled(true)` on a focused field resigns it just as surely
            // as unmounting it — the same trap as `middle` above, by a second
            // route. Neither recording state disables it; nobody is typing
            // mid-recording anyway, and the cost of pretending otherwise is
            // the keyboard.
            //
            // The drawer DOES disable it (0071), and safely: `openGuided`
            // clears `fieldFocused` before raising the drawer, so there is
            // never a first responder here for this to resign. Without it, a
            // tap on the words would raise the system keyboard on top of the
            // drawer — two input surfaces stacked over a field neither of
            // them can show.
            .disabled(transcribing || guided != nil)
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
            // The meter lives here, above the disc, in both modes.
            if transcribing {
                ProgressView()
                    .tint(Tokens.textPrimary)
                    .transition(.opacity)
            } else if nothingHeard && !showField {
                nothingHeardNotice
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 52)
                    .transition(.opacity)
            } else if isRecording && !showField {
                // Above the disc, not below it: a thumb resting on a 104pt
                // button covers everything under it, so the one moment this
                // exists for is the one moment it could not be seen.
                //
                // Wider than it looks like it needs to be. At a polite gap the
                // meter and the disc were closer to each other than either was
                // to anything else on the screen, so they read as one object
                // with a fringe. This is enough for the meter to be its own
                // thing while still obviously belonging to the button.
                Group {
                    if micWarming { WarmingDots() }
                    else {
                        RecordingTrace(color: Tokens.textPrimary, active: !reduceMotion)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 52)
                .transition(.opacity)
            }
            // The main state's mic and its two flanking options are NOT here:
            // they live in the footer, at thumb height. The middle stays empty
            // so the prompt has room to breathe above them.
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: isMain)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isRecording)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: transcribing)
    }

    /// The three ways in: guided on the left, speak in the middle, type on
    /// the right. Bottom-aligned so the two 44pt targets sit against the mic
    /// disc's lower edge rather than at its centre.
    ///
    /// It sits in the FOOTER, not the middle: every way into a reflection
    /// should be reachable without shifting your grip, and the intercept
    /// fires one-handed by definition. The mic used to float in the centre of
    /// the screen with the keyboard stranded below it.
    ///
    /// Recording empties the screen (0068): while a finger is down, the two
    /// flankers go. They fade with `.opacity`, **never** with an `if` —
    /// removing them from the hierarchy re-centres this `HStack` and slides the
    /// disc out from under the thumb that is holding it.
    private var heroRow: some View {
        HStack(alignment: .bottom, spacing: 32) {
            // Both flankers are real controls now (0071 gave the left one its
            // destination), so both hide exactly the same way while a
            // recording is running and come back the same way afterwards.
            guidedToggle.hiddenWhileRecording(isRecording)
            heroMic
            keyboardToggle.hiddenWhileRecording(isRecording)
        }
    }

    /// The third way in (0071): answer with buttons instead of words. It sat
    /// here as an inert `Image` from 2026-08-02, put there to find out whether
    /// a third affordance crowded this row before anyone built the flow behind
    /// it. It did not, and this is the flow.
    ///
    /// Styled identically to the keyboard toggle beside it, which is what the
    /// placeholder was proving: the two quiet options flank the mic without
    /// competing with it.
    private var guidedToggle: some View {
        Button { openGuided() } label: {
            Image(systemName: "text.bubble")
                // Pinned: a glyph inside the fixed 44pt tap target below.
                .font(.system(size: 22))
                .foregroundStyle(Tokens.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Named, then explained: the label is what the drawer calls itself, so
        // the two agree, and the hint carries what a glyph beside a mic and a
        // keyboard conveys at a glance and a name alone does not.
        .accessibilityLabel("Quick Reflect")
        .accessibilityHint("Answer with buttons instead of typing or speaking")
    }

    /// Pinned: the hero glyph inside a fixed 104pt disc.
    private var heroMic: some View {
        HoldToSpeakMic(diameter: 104, glyphSize: 32,
                       phase: micPhase,
                       isWarming: micWarming,
                       onPressBegan: micPressBegan,
                       onPressEnded: micPressEnded,
                       onTap: startRecording)
    }

    // MARK: Footer — recording controls, or the accessory row + action

    /// Note which branch a recording takes: the same one as the main state, in
    /// **both** modes, so `heroRow` (and the gesture recogniser inside it) is
    /// never rebuilt while a finger is on it. The only wholesale swap left is
    /// `transcribing`, and by then the finger is long gone.
    private var footer: some View {
        ActionStack {
            if transcribing {
                Text("Transcribing…")
                    .font(.amLabel)
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                accessoryRow
                actionSlot
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isRecording)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: transcribing)
        // The mic lives here now, so the main-to-typing swap is a footer
        // change and has to animate here rather than in `hero`.
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: isMain)
    }

    /// Above the action. On the bare main screen this is the whole choice of
    /// ways in (`heroRow`, mic included) sitting at thumb height. Once there
    /// are words, it shrinks to the keyboard toggle and the small mic — the
    /// always-there "speak instead" — pinned right.
    /// Keyed on `showField` alone, not on `isMain` (0068). A hold renders
    /// through here too, and it must land in the same branch as the state it
    /// started from, or the mic is torn down and rebuilt under the finger.
    @ViewBuilder
    private var accessoryRow: some View {
        if !showField {
            heroRow
                .frame(maxWidth: .infinity)
                // Lifts the row off the Skip action (ActionStack's own 16 plus
                // this). Padding here rather than a wider ActionStack spacing:
                // the stack's whole job is keeping the primary button on the
                // same pixels everywhere, so the slack goes above it.
                .padding(.bottom, Tokens.Space.l)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        } else {
            // `smallMic` is the LAST child of this HStack in both branches, so
            // it keeps its position in the tuple and therefore its identity:
            // entering the hold never rebuilds the gesture under the finger.
            // It also stays pinned to the trailing edge either way, so the
            // disc does not move a pixel.
            HStack(spacing: 12) {
                if nothingHeard {
                    nothingHeardNotice
                    Spacer(minLength: 0)
                } else if isRecording {
                    // The same meter the hero shows, so one thing means
                    // "recording" everywhere rather than two. It spans the row
                    // up to the disc, which is the only place in this row it
                    // can go: tucked beside the disc it was both too small to
                    // read and sitting under the thumb pressing the disc — the
                    // same thing that moved the hero's meter above its own
                    // button. Spanning puts its middle, where the movement is,
                    // well clear of the hand. Dots until the microphone is
                    // actually open, in the same span so nothing jumps when it
                    // opens.
                    if micWarming {
                        WarmingDots().frame(maxWidth: .infinity)
                    } else {
                        RecordingTrace(color: Tokens.textPrimary, active: !reduceMotion,
                                       width: nil)
                    }
                } else {
                    Spacer(minLength: 0)
                    keyboardToggle
                        .opacity(fieldFocused ? 0 : 1)   // raise the keyboard again when it's down
                        .allowsHitTesting(!fieldFocused)
                        .accessibilityHidden(fieldFocused)
                }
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
        .buttonStyle(.plain)
        .accessibilityLabel("Type instead")
    }

    /// Pinned: a glyph inside the fixed 44pt sand disc. The same control as the
    /// hero, at the other size.
    ///
    /// It does NOT grow for a hands-free session, though that read well as a
    /// mock-up. Animating `diameter` glides the circle but the glyph is a
    /// symbol at a point size, and a symbol re-rasterises at discrete sizes
    /// rather than interpolating — so the ink inside stepped while the sand
    /// around it slid, on top of the replace transition and the 1.04 press
    /// scale already firing on the same phase change. Growing it smoothly
    /// would mean `scaleEffect` on the whole disc, which is a different
    /// argument to have than the one this was worth.
    private var smallMic: some View {
        HoldToSpeakMic(diameter: 44, glyphSize: 18,
                       phase: micPhase,
                       isWarming: micWarming,
                       // It becomes the send target while held, the way a
                       // compose mic does — the words are travelling towards
                       // it, so it points the way.
                       heldGlyph: "arrow.up",
                       onPressBegan: micPressBegan,
                       onPressEnded: micPressEnded,
                       onTap: startRecording)
    }

    /// The primary slot. Every occupant keeps `Tokens.primaryHeight`, so
    /// nothing below the mic reflows when a hold begins.
    ///
    /// In after-closing mode the main-state slot is EMPTY, deliberately in
    /// both the idle and recording branches (0078, Ananta): with no Skip
    /// there is nothing to hold space for, so the mic row sits down where
    /// the slot was. Empty in BOTH branches or starting a hold would grow
    /// the footer and slide the disc out from under the finger — the exact
    /// reflow this slot's height rule exists to prevent. The Save capsule
    /// still appears with the field, alongside the keyboard's own arrival.
    private var actionSlot: some View {
        Group {
            if isRecording {
                // With the keyboard up, Save stays put and goes inert rather
                // than vanishing: an empty gap under the row read as something
                // having broken.
                if showField {
                    PrimaryAction("Save reflection") {}
                        .disabled(true)
                        .opacity(0.4)
                } else if reflectionMode != .afterClosing {
                    warmingSlot
                }
            } else if showField {
                // Keyboard raised (or words already present): the full solid ink
                // capsule, always enabled — no dimmed/disabled in-between. Tapping
                // it commits whatever's there, even nothing, and shows the
                // reached-count confirmation with the mirror option.
                PrimaryAction("Save Reflection") { save() }
            } else if reflectionMode != .afterClosing {
                // Audio-first main state: the Skip ghost, muted grey. It occupies
                // the primary slot (it morphs into Save in place), so it keeps
                // that slot's height. Tapping opens the app straight away.
                // (No Skip in after-closing: the session screen is reached by
                // choosing to tap the question; the header's ✕ is the way back.)
                SecondaryAction("Skip & Open \(target.displayName)",
                                      height: Tokens.primaryHeight) { skipAndOpen() }
            }
        }
        .id("\(isRecording)-\(showField)-\(openFailed)")
        .transition(.opacity)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: showField)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isRecording)
    }

    /// What the finger is currently doing, in the slot the Skip ghost just
    /// vacated. Not an instruction: it exists only while a finger is down, it
    /// changes as that finger moves, and the armed version stands in front of
    /// the only destructive outcome in the flow.
    ///
    /// Hidden from VoiceOver, which cannot perform the gesture it describes.
    /// The slot the Skip ghost vacates while recording. It holds its height and
    /// otherwise says nothing. The meter above the disc and the disc's own
    /// glyph are the whole story; a line of words underneath was a second
    /// telling of it.
    /// Deliberately not `accessibilityHidden`: a VoiceOver user has even less
    /// to go on here than anyone else, since the empty field is the only other
    /// evidence that nothing landed.
    private var nothingHeardNotice: some View {
        Text("Sorry, couldn't catch that.")
            .font(.amCaption)
            .foregroundStyle(Tokens.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// Show it, then take it away. It is a note about the last few seconds, not
    /// a state of the screen, so it should not still be sitting there a minute
    /// later.
    private func reportNothingHeard() {
        noticeTask?.cancel()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { nothingHeard = true }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { nothingHeard = false }
        }
    }

    private var warmingSlot: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Tokens.primaryHeight)
    }

    // MARK: Actions

    /// The keyboard toggle / tapping the words: reveal the field, then focus it. The
    /// field is inserted this update, so focus on the next runloop when its responder
    /// exists (setting focus on a not-yet-mounted field is dropped).
    private func raiseKeyboard() {
        typing = true
        DispatchQueue.main.async { fieldFocused = true }
    }

    // MARK: The guided drawer (0071)

    /// Open the drawer. Drops the keyboard first, for the reason a keyboard
    /// drops when another input surface takes its place: two of them stacked
    /// would leave the drawer somewhere above the middle of the screen with
    /// the field hidden behind both.
    ///
    /// Refused while the mic is open, in either mode and through the
    /// transcription gap, on the same reasoning that hides the ✕ there: a
    /// screen rearranging itself around a live recording is how spoken words
    /// get lost. Nothing is denied for long — every recording resolves on its
    /// own.
    private func openGuided() {
        guard !micIsOpen, guided == nil else { return }
        fieldFocused = false
        typing = false
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
            guided = GuidedAnswers(script: reflectionMode == .afterClosing
                                   ? GuidedScript.afterClosing
                                   : GuidedScript.standard)
        }
    }

    /// A chip. Record it, rewrite the draft, and close the drawer if that was
    /// the last question — the flow ends on the ordinary save view, with the
    /// sentence in the field and the mic and keyboard still there, because the
    /// whole point is that this produces a normal reflection someone can still
    /// make their own.
    private func chooseGuided(_ option: Int) {
        guard var answers = guided else { return }
        answers.choose(option)
        usedGuided = true
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            guided = answers.isComplete ? nil : answers
        }
        writeGuidedDraft(answers)
    }

    /// Backspace. Mid-script it steps back and drops the clause that step
    /// added; on the first question there is nothing to drop, so it closes.
    private func backGuided() {
        guard var answers = guided else { return }
        guard answers.canGoBack else { closeGuided(); return }
        answers.back()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { guided = answers }
        writeGuidedDraft(answers)
    }

    /// Swiped away, or backed out of the first question. A dismissal, never a
    /// discard: whatever was answered stays in the field, because those words
    /// are as real as any others and the mic has never thrown away a
    /// half-finished sentence either.
    private func closeGuided() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { guided = nil }
    }

    /// Recompose the draft from the answers so far.
    ///
    /// A full rewrite rather than an append, because Back has to be able to
    /// take a clause away again and there is no honest way to un-append a
    /// string. It is also why it stands down the moment the user has typed or
    /// spoken: once they have made the sentence theirs, the drawer no longer
    /// owns the field, and a later chip must not overwrite their words.
    ///
    /// `ignoreNextDraftChange` is not optional here. `onChange(of: draft)`
    /// treats every edit it was not warned about as typing, so without this
    /// the first chip would mark the keyboard as used and every guided
    /// reflection would save as `mixed` — the exact trap transcription
    /// already sets this flag to avoid.
    private func writeGuidedDraft(_ answers: GuidedAnswers) {
        guard !usedKeyboard, !usedVoice else { return }
        let sentence = answers.sentence(appName: target.displayName) ?? ""
        guard sentence != draft else { return }
        ignoreNextDraftChange = true
        draft = sentence
    }

    private func start() {
        guard !started else { return }
        started = true
        logInterception()
        // Off the main thread, and nothing here touches the audio session:
        // that raced `start()` and broke the first press (0068). Only the
        // permission read and the taptic engine are warmed, both of which are
        // first-touch costs the press should not pay.
        Haptics.prepare()
        recorder.prepareForUse()
        // No auto-focus: the reflection lands calmer without the keyboard animating
        // up over the intercept. The keyboard toggle or the mic each raise it.
    }

    /// Log the interception the moment the screen shows — a reach counts even if the
    /// user taps nothing (locks the phone, swipes home). The reach is the whole
    /// record; what happens after is deliberately not tracked (0054).
    private func logInterception() {
        guard loggedReach == nil else { return }
        let r = Reach(target: target, at: startedAt, surface: surface,
                      intercepted: true)
        ctx.insert(r); loggedReach = r
        try? ctx.save()
    }

    /// Write the words onto the reach. Idempotent; never touches the reach's
    /// identity. Reflection text lives here and nowhere else (0045).
    private func saveContent() {
        guard let r = loggedReach else { return }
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
        Haptics.success()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { saved = true }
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
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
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
    ///
    /// Not in after-closing mode (0078): there is no live reach to shield, and
    /// arming the OPEN side's window here would make a re-open within it read
    /// as a cooldown echo — swallowing the reach row that re-open should mint.
    private func closeToMirror() {
        discardLiveRecording()
        saveContent()
        if reflectionMode != .afterClosing { RetriggerGuard.stamp(target.id) }
        finish()
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        recorder.release()   // hand the mic back, and let their audio resume
        onFinish()
    }

    // MARK: Recording

    /// The tap path: hands free, ended by activating the same button again.
    /// Reached only from VoiceOver, which cannot hold a drag gesture — a
    /// sighted tap arrives as a press and resolves in `micPressEnded`.
    ///
    /// It takes the mode **before** awaiting the recorder, for the same two
    /// reasons the press path does. It is the feedback (the disc becomes a stop
    /// button and the dots appear, rather than a second of nothing while the
    /// microphone opens), and it is what makes a second activation land on the
    /// stop branch below instead of starting a rival recording: two starts in
    /// flight both assign `recordingRel`, and the superseded one assigns nil,
    /// so whichever finished last decided whether there was a file — a stop
    /// button with nothing behind it if that went the wrong way.
    private func startRecording() {
        guard !transcribing else { return }
        if mode == .handsFree {
            Task { await startTask?.value; confirmRecording() }
            return
        }
        guard mode == .none else { return }
        noticeTask?.cancel()
        nothingHeard = false
        mode = .handsFree
        Haptics.impact(.rigid)
        startTask = Task {
            // `start()` asks for permission itself now, so this does not.
            let rel = await recorder.start()
            // Ended while the microphone was still opening. Same shape as the
            // press path: do not install a recording nobody is waiting for.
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
        }
    }

    /// A finger landed on the mic. Start capturing immediately: waiting for a
    /// hold threshold would eat the first half second of speech, which on this
    /// screen is usually the verb of the sentence. Whether this turns out to be
    /// a tap or a hold is decided at release, on the same recording.
    ///
    /// Deliberately does NOT dismiss the keyboard. That is the tap path's job,
    /// once we know it was a tap: dropping the keyboard mid-press slides the
    /// whole footer down and moves the mic out from under the finger.
    private func micPressBegan() {
        guard !transcribing else { return }
        // The same disc ends the hands-free session it started. That flow used
        // to hand off to a ✕/✓ pair; now the button simply becomes a stop
        // button, so pressing it again is the obvious thing and the screen
        // never rearranges itself around a recording.
        if mode == .handsFree {
            Haptics.impact(.soft)
            Task { await startTask?.value; confirmRecording() }
            return
        }
        guard mode == .none else { return }
        // **Nothing is allowed to gate this.** Not a framework call, not a
        // permission read, not a cached answer to one. The previous version
        // waited on whether a hold was permitted, and a press arriving before
        // that answer took a fallback path with no haptic at all — so the very
        // first press of the app sat silent for seconds while a question was
        // being answered that it did not need answered. Feedback is the one
        // thing that must never queue behind anything.
        //
        // So: state and haptic now, unconditionally. `start()` sorts out
        // permission itself, and if it comes back empty-handed the hold is
        // withdrawn below.
        fingerDown = true
        noticeTask?.cancel()
        nothingHeard = false   // a new attempt supersedes the last one's verdict
        mode = .hold
        Haptics.impact(.rigid)
        startTask = Task {
            let rel = await recorder.start()
            // Claim it for `.handsFree` as well as `.hold`. A quick release
            // turns this very recording into the hands-free session, and
            // checking for `.hold` alone dropped the file on every tap: the
            // recorder was live, `recordingRel` was nil, and the ✓ then had
            // nothing to transcribe.
            guard mode != .none else {
                _ = recorder.stop()
                if let rel {
                    try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
                }
                return
            }
            recordingRel = rel
            guard rel != nil else { mode = .none; return }   // refused; do not pretend
            // The third beat. A press this slow needs its own "now" — the
            // haptic on touch said the press landed, the dots said we were
            // working, and this says the microphone is finally hearing you.
            // Lighter than the press, because it confirms rather than announces.
            Haptics.impact(.light)
            // The recording outlived its press: the permission alert took the
            // touch, or opening the mic outlasted a short hold. There is no
            // finger to release, so hand it to the flow that has buttons —
            // unless a release is already resolving it, which is what
            // `transcribing` means here.
            if !fingerDown, mode == .hold, !transcribing { mode = .handsFree }
        }
    }

    /// Each branch settles the UI immediately and then waits for the recorder
    /// before touching the file. The wait matters on the very first hold, where
    /// opening the microphone can outlast a short one: resolving without it
    /// would stop a recording that had not started and throw away the words.
    private func micPressEnded(_ elapsed: TimeInterval) {
        fingerDown = false
        guard isHolding else { return }
        if elapsed < HoldToSpeakMic.tapThreshold {
            // Too quick to have been a hold, so it was a tap. The recording
            // simply carries on into the hands-free flow with its audio
            // intact — nothing spoken during those milliseconds is lost, and
            // nothing needs resolving yet.
            //
            // And the keyboard stays exactly where it was. Dropping it here is
            // what made a tap on the small mic unpredictable: with no words
            // typed yet, losing focus cleared `typing`, which cleared
            // `showField`, which swapped the compose row out for the hero mic
            // mid-recording. With words, it merely stole the keyboard. Neither
            // was asked for; the recording is not a reason to stop editing.
            mode = .handsFree
        } else {
            // `transcribing` carries the UI out of the hold — the footer checks
            // it first — while `mode` deliberately stays `.hold` until the
            // recording has actually landed.
            //
            // Clearing it here instead was a real bug: the in-flight `start()`
            // bails on `mode == .none` and tears its own recording down, so a
            // hold that outran the microphone opening (which is every first
            // hold, since that takes about a second) resolved with nothing to
            // transcribe. The words were gone and nothing said so.
            transcribing = true
            Haptics.impact(.soft)
            Task { await startTask?.value; confirmRecording() }
        }
    }

    /// Stop, then transcribe the file into the field. Every resolution is this
    /// one now: there is no discard-by-gesture, only leaving the screen.
    private func confirmRecording() {
        _ = recorder.stop()   // also disowns any start still in flight
        mode = .none
        guard let rel = recordingRel else { transcribing = false; return }
        recordingRel = nil
        transcribing = true
        Task {
            let text = await Transcriber.transcribe(JournalRecorder.url(forRelPath: rel))
            transcribing = false
            if text == nil || text?.isEmpty == true { reportNothingHeard() }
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

    /// The only discard there is (0068). Leaving the screen mid-recording stops
    /// and drops it, so nothing strands a mic session or a stray file. Sliding
    /// to cancel is gone: nothing is sent anywhere, the words land in a field
    /// you can edit, and a hidden gesture that destroyed them was the single
    /// irreversible thing in the flow.
    private func discardLiveRecording() {
        // `recorder.isRecording`, not `isRecording`: this asks whether the
        // hardware is running, which is the thing that needs stopping.
        guard recorder.isRecording else { return }
        _ = recorder.stop()
        deleteRecordingFile()
        recordingRel = nil
        mode = .none
    }

    private func deleteRecordingFile() {
        if let rel = recordingRel {
            try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
        }
    }
}

private extension View {
    /// Recording empties the screen (0068), in either mode. Everything that is
    /// not the recording goes, but it goes by fading, never by leaving the
    /// hierarchy: the mic sits in an `HStack` between two of these, and
    /// removing them would re-centre it out from under the thumb.
    ///
    /// Three modifiers, because invisible is not enough — a stray thumb could
    /// still hit it and VoiceOver would still offer it.
    func hiddenWhileRecording(_ recording: Bool) -> some View {
        opacity(recording ? 0 : 1)
            .allowsHitTesting(!recording)
            .accessibilityHidden(recording)
            .animation(.snappy(duration: 0.18), value: recording)
    }
}

/// The recording meter: segments reading the level, lighting outward from the
/// middle.
///
/// Solid marks on a light ground, because that is what the rest of this screen
/// is made of. Six attempts at a soft halo failed for one reason, which Ananta
/// named: the app is flat fills and hard edges throughout, and an object made
/// of opacity reads as weak beside them however it is tuned.
///
/// Every number below was dialled by hand against a live signal rather than
/// guessed. Two of them carry the family resemblance to `DotPlot`, which is
/// what the screen was measured against: a resting segment is exactly as tall
/// as it is wide, so the meter rests as a **row of dots** and grows into bars;
/// and unlit segments sit at 0.3, the same weight as `chartMuted`, rather than
/// fading almost to nothing.
struct RecordingTrace: View {
    var color: Color
    var active: Bool
    /// Nil fills whatever the row offers, which is what the compose bar wants:
    /// everything up to the disc.
    var width: CGFloat? = 176
    var height: CGFloat = 26
    /// Pins the level for a snapshot golden; a live microphone is not
    /// reproducible.
    var levelOverride: CGFloat?

    @State private var levels: [CGFloat] = Array(repeating: 0.03, count: 56)
    @State private var smoothed: CGFloat = 0
    private let timer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    /// How much of each reading to take. A raw meter spikes on every consonant,
    /// and the meter style quantises that into segments — so every spike became
    /// a segment popping on and off and the whole thing juddered. The mock-up
    /// looked smooth because it was fed a synthetic sine, not a microphone.
    ///
    /// Rising faster than falling, so a word arrives promptly and the gap after
    /// it decays rather than dropping out.
    private static let attack: CGFloat = 0.35
    private static let release: CGFloat = 0.12

    var body: some View {
        Canvas { ctx, size in draw(ctx, size) }
        .frame(width: width, height: height)
        .onReceive(timer) { _ in
            guard active else { return }
            let raw = JournalRecorder.shared.level()
            let k: CGFloat = raw > smoothed ? Self.attack : Self.release
            smoothed += (raw - smoothed) * k
            var next = levels
            next.removeFirst()
            next.append(smoothed)
            levels = next
        }
        .accessibilityHidden(true)
    }

    /// Fifteen segments lighting from the centre outward. No history: it is a
    /// level meter, and it looks the same at one second as at thirty. A clock
    /// carried duration for a while and was not missed; if it ever is, that is
    /// the thing to bring back rather than more movement here.
    private static let segments = 15
    private static let barWidth: CGFloat = 3
    private static let gap: CGFloat = 6
    private static let tallest: CGFloat = 24
    /// Equal to `barWidth`, so an unlit segment is a circle.
    private static let resting: CGFloat = 3
    /// How much shorter each segment gets going outward. At 3 the fall exactly
    /// spans the range: the middle reaches `tallest`, and the outermost pair
    /// tops out at `resting` — still a dot even at full voice. So the lit shape
    /// is a clean pyramid rather than a block with rounded corners.
    private static let taper: CGFloat = 3
    /// `Tokens.chartMuted`'s weight. The dot chart never fades anything; it has
    /// two solid tones, and the meter reads as its sibling for having the same.
    private static let unlit: Double = 0.3

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let n = Self.segments
        let total = CGFloat(n) * (Self.barWidth + Self.gap) - Self.gap
        let x0 = (size.width - total) / 2
        let reach = CGFloat(n) * (levelOverride ?? levels.last ?? 0) / 2
        for i in 0..<n {
            let fromMiddle = abs(CGFloat(i) - CGFloat(n - 1) / 2)
            // Fractional, not on-or-off: a segment at the edge of the lit
            // region fades in over its last half step instead of appearing
            // whole, which is half of why this used to judder.
            let on = min(1, max(0, reach - fromMiddle + 0.5))
            let full = max(Self.resting, Self.tallest - fromMiddle * Self.taper)
            let h = Self.resting + (full - Self.resting) * on
            let rect = CGRect(x: x0 + CGFloat(i) * (Self.barWidth + Self.gap),
                              y: size.height / 2 - h / 2,
                              width: Self.barWidth, height: h)
            ctx.fill(Path(roundedRect: rect, cornerRadius: Self.barWidth / 2),
                     with: .color(color.opacity(Self.unlit + (1 - Self.unlit) * on)))
        }
    }
}
