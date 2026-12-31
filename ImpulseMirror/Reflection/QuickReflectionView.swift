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
    /// Which face this screen wears (0087). `.afterClosing` branches the
    /// prompt, the guided script, and `occasion`, which decides the rest: the
    /// buttons, the confirmation, and whether closing arms the cooldown
    /// (0094). The mic, keyboard, drawer, and save/commit machinery are
    /// mode-blind.
    var reflectionMode: ReflectionMode = .beforeOpening
    /// An existing `Reach` to write onto (0090), rather than one to mint.
    /// Set on a notification's tap-through: that open's row was written
    /// when the notification was posted, and a second row here would count
    /// the same open twice.
    var adoptedReachId: UUID? = nil
    /// They tapped the question on its notification (0094). The drawer is up
    /// as the screen arrives, and asks that question first.
    var fromNotification = false
    /// Asks the system to open the app. `TargetLauncher` owns the
    /// two-kinds-of-claim story (custom scheme vs universal link), and the
    /// connect guide's test goes through it too (0087). A property so that a
    /// test can give the answer: a simulator has none of these apps (0094).
    var launch: @MainActor (URL, @escaping (Bool) -> Void) -> Void = TargetLauncher.open
    /// The microphone, and the words that come out of a recording. Properties
    /// for the same reason: a simulator asks permission for the one and has no
    /// speech model for the other (0094).
    var startRecording: @MainActor () async -> String? = { await JournalRecorder.shared.start() }
    var transcribe: @MainActor (URL) async -> String? = { await Transcriber.transcribe($0) }
    /// Asks iOS not to stop the app before those words are on the reach. What
    /// comes back says that they are.
    var holdOpen: @MainActor () -> @MainActor () -> Void = { ExtraTime.ask(for: "Spoken words") }
    /// What time it is. A test comes back hours later (0094).
    var clock: () -> Date = Date.init
    #if DEBUG
    /// The first thing a finger would do, taken on arrival (0094). A test
    /// changes it to have the next thing done.
    var previewStep: PreviewStep? = .launchArgument
    #endif
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool
    /// The least the field shrinks to: one line, or they could not see what
    /// they type.
    @ScaledMetric(relativeTo: .body) private var answerLine: CGFloat = 22

    // Audio: record, then transcribe into the field. Once transcribed, the
    // audio file is thrown away — only the text is kept (0045). There is no
    // discard: 0068 removed cancel from both flows, so a recording only ever
    // resolves one way.
    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var transcribing = false
    @State private var isSlow = false     // transcribing for long enough to offer a way on (0094)
    /// Whether a recording session is open, as the *screen* understands it.
    /// `recorder.isRecording` cannot carry this: opening the microphone takes
    /// about a second, and this is true through that whole warm-up while the
    /// hardware is not yet running. It is demoted to a device-liveness detail,
    /// asked only when we need to know whether hardware needs stopping.
    @State private var isRecording = false
    /// The in-flight `recorder.start()`. A stop tap can outrun it, so every
    /// resolution awaits this before deciding what to do with the file.
    @State private var startTask: Task<Void, Never>?
    /// Where the answer field is, so the swipe-to-dismiss gesture can leave
    /// drags that belong to it alone.
    @State private var fieldRect: CGRect = .zero
    /// A recording came back with no words in it. Said out loud, briefly,
    /// because silence is the one outcome the screen cannot show by itself.
    @State private var nothingHeard = false
    @State private var noticeTask: Task<Void, Never>?

    @State private var loggedReach: Reach?
    /// What the reach says that was not written here (0094). The field opens
    /// empty and never shows it, so `saveContent` keeps it.
    @State private var earlier: (words: String, method: String?)?
    /// What this screen wrote there last, which is how `saveContent` tells.
    @State private var written: String?
    @State private var started = false
    @State private var dismissed = false
    /// Another question has taken the screen (0094). What this one still had
    /// under way must end quietly: the router and the microphone are shared,
    /// and by now they belong to the other.
    @State private var isReplaced = false
    @State private var typing = false     // keyboard raised via the toggle / tap (vs. the audio-first main)
    @State private var saved = false      // words saved → the "reached N times / open" confirmation
    @State private var openFailed = false // the scheme opened nothing; say so rather than vanish
    // Leaving the app closes an untouched question (0094), so the screen has
    // to know when it has been seen, when it is away, and when it is away only
    // because it is opening the app.
    @State private var seenAt: Date?     // when they came to it, or came back to it
    @State private var leftAt: Date?     // and when they left it again
    @State private var isOld = false     // found again long after the reach
    @State private var isAway = false
    @State private var isOpeningApp = false
    @State private var hasOpenedApp = false
    @State private var reachCountToday = 0

    // Provenance of the words, for later analysis (typed vs spoken vs buttons vs mixed).
    @State private var usedKeyboard = false
    @State private var usedVoice = false
    @State private var usedGuided = false
    @State private var ignoreNextDraftChange = false   // the programmatic transcription / guided edit

    /// The guided drawer's state, or nil when it is closed (0071). A form,
    /// not a latch: it is thrown away with the screen and never persisted.
    ///
    /// Until something has opened or closed it, whether it is up is a matter of
    /// how they got here (0094). Read rather than set on arrival: setting it
    /// would come a frame late, and that frame is the empty page.
    private var guided: GuidedAnswers? {
        get { drawerMoved ? drawer : fromNotification ? GuidedAnswers(script: script) : nil }
        nonmutating set { drawer = newValue; drawerMoved = true }
    }
    @State private var drawer: GuidedAnswers?
    @State private var drawerMoved = false

    /// What the drawer asks here, however often it is opened.
    private var script: [GuidedQuestion] {
        GuidedScript.script(for: reflectionMode, tapped: fromNotification, isCustom: target.isCustom)
    }

    // No accent colour on this screen — ink + sand carry everything (style
    // spec). The palette itself lives in Tokens (0060); this view names only
    // semantic tokens.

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
    /// Recording, but the recorder has not landed yet. Opening a microphone is
    /// slow enough to see, so the screen says so rather than implying it is
    /// already listening.
    private var micWarming: Bool { isRecording && recordingRel == nil }
    /// The whole "the screen is busy capturing words" condition: a recording,
    /// or the transcription that follows it.
    private var micIsOpen: Bool { isRecording || transcribing }
    /// Closed from in here, or replaced from outside.
    private var isOver: Bool { dismissed || isReplaced }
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

    /// What this question is about (0094).
    ///
    /// A Mac app has no address and still counts as opening: it is already
    /// running behind the panel, and finishing hands it back.
    private var occasion: ReflectionExits.Occasion {
        if reflectionMode == .afterClosing { return .afterClosing }
        if surface == Surface.manual.rawValue { return .journal }
        return target.canDeepLink || target.bundleIdentifier != nil ? .opening : .noAddress
    }

    /// Which way out each state offers. All of the choosing is in there; this
    /// view only draws the answer.
    private var exits: ReflectionExits {
        ReflectionExits(occasion: occasion,
                        startedFromMirror: Surface(rawValue: surface)?.startsInApp == true,
                        showsField: showField,
                        isRecording: isRecording,
                        isTranscribing: transcribing,
                        isSlow: isSlow,
                        isSaved: saved,
                        openFailed: openFailed,
                        hasAnswer: hasText || guided?.canGoBack == true,
                        wasSeen: seenAt != nil,
                        isOpeningApp: isOpeningApp)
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
                    VStack(alignment: .leading, spacing: 0) {
                        promptBlock
                        middle
                    }
                    .overlay { emptySpace }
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
            // Nothing behind a backdrop is tappable. Without this the mic is
            // still live under a blur that says it is not, and brushing it
            // mid-flow starts a recording nobody can see.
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
            // mid-recording — and an overlay restructures
            // neither. It is also simply what it is: a keyboard covering the
            // bottom of a screen that is otherwise untouched.
            //
            // The frame is the screen's, whatever is in it: at the largest type
            // the page is taller, and the drawer went down with its foot (0094).
            .frame(minHeight: 0, maxHeight: .infinity)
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
        // iOS photographs the app on its way out and shows that picture on the
        // way back in, and SwiftUI takes a cover down a moment too late for
        // it. So once leaving has closed this, draw plain paper: the question
        // they walked away from flashed up again on every return (0094).
        .overlay {
            if dismissed, isAway { Tokens.surface.ignoresSafeArea() }
        }
        // VoiceOver's own gesture for closing what is in front. With the ✕ gone
        // it is the way back to the mirrors that does not lead through the app
        // switcher (0094). Not over a recording, which its own disc ends.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) {
            if guided != nil { closeGuided() } else if !micIsOpen { closeToMirror() }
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
        // An EMPTY field is not exempt (0094). It has no words to select, no
        // text to scroll and so no interactive dismissal either, and it fills
        // the screen: exempting it left no natural place to swipe, on the one
        // state whose way back to Skip is this gesture.
        //
        // Simultaneous so it rides alongside taps on pills and buttons rather
        // than blocking them.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .named(Self.space))
                .onEnded { value in
                    guard !hasText || !fieldRect.contains(value.startLocation) else { return }
                    if value.translation.height > 40 { lowerKeyboard() }
                }
        )
        // Keyboard down with nothing typed → fall back to the audio-first hero.
        .onChange(of: fieldFocused) { _, focused in
            if !focused { typing = false }
        }
        // Track keyboard use for provenance. Transcription edits the draft
        // programmatically and flags themselves via `ignoreNextDraftChange`, so only
        // real typing edits mark the keyboard as used.
        //
        // An emptied field is a blank page (device find, 2026-09-03), so
        // provenance restarts with it. The latches used to outlive the words
        // they described: speak, delete everything, open Quick Reflect, and
        // `writeGuidedDraft`'s stand-down guard still saw `usedVoice` (and
        // `usedKeyboard` — deleting counts as typing), so the chips advanced
        // and wrote nothing. Here and not in `openGuided`, because typed words
        // are not `mixed` with a button sentence that is gone either (0094).
        .onChange(of: draft) { _, _ in
            if ignoreNextDraftChange { ignoreNextDraftChange = false }
            else { usedKeyboard = true }
            if !hasText { usedKeyboard = false; usedVoice = false; usedGuided = false }
        }
        // Leaving the app mid-recording ends it: nothing else ever would —
        // the microphone stays open, the idle timer stays disabled so the
        // phone would not sleep, and whatever audio we interrupted stays
        // silenced. Treated as a stop-and-keep rather than a discard (this
        // screen exists to collect the words, and the ones already spoken
        // are real), so it goes through the same latched stop as the tap,
        // which also waits out a still-warming start instead of tearing it
        // down and losing what was said.
        //
        // `.background` only — NOT `.inactive`, reversing 0068's rule along
        // with the hold it was written for. A hold had a gesture to lose
        // when the app resigned active; a hands-free recording does not, so
        // Control Center or a system alert over the app is no reason to
        // stop. Ending on `.inactive` had two recorded casualties: the
        // first-run permission alert resigns active, so it killed the very
        // recording the user was busy authorizing, and the `.inactive` that
        // can follow the intercept's own appearance made a fresh tap look
        // exactly like a tap that failed.
        //
        // `!transcribing` closes the latch's second door: a stop the tap
        // already latched must not be resolved again from here, or the
        // second pass clears the latch while the first's transcription is
        // still in flight.
        //
        // The same moment closes a question nobody touched (0094), and
        // `.inactive` is no reason for that either. `initial` because a
        // question that arrives in an app already active sees no change.
        .onChange(of: scenePhase, initial: true) { before, phase in
            // Not once closed: that would lift the paper off the old question
            // while the cover is still on its way down.
            if phase == .active, !dismissed {
                if isAway || seenAt == nil { seenAt = clock() }
                isAway = false
            }
            // `leave()` arms the window too, but by the link in the status bar
            // the app is open again before the background comes (0094).
            if before == .active, phase == .inactive, isStillTheReach { RetriggerGuard.stamp(target.id) }
            guard phase == .background else { return }
            if isRecording, !transcribing {
                // Logged because this is the other way a recording can end
                // with nothing on screen to say why.
                Log.interception.error("mic ended by scene phase: \(String(describing: phase), privacy: .public)")
                stopRecording()
            }
            // Not on the Mac: the panel stands outside any scene, so there is
            // no phase to read, and it has a close button of its own.
            #if os(iOS)
            isAway = true
            leave()
            // Not when they have not been back in between: iOS wakes the app too.
            if let seenAt, seenAt > leftAt ?? .distantPast {
                if !isStillTheReach { isOld = true }
                leftAt = clock()
            }
            #endif
        }
        // The app is coming forward, and leaving closes this screen (0094).
        // Closing it any sooner slid it away under the switch, where iOS could
        // photograph it halfway. The wait is for a switch that never comes.
        .task(id: hasOpenedApp) {
            guard hasOpenedApp, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            finish()
        }
        // Words normally take a second or two. But the first recording on a
        // phone can wait for iOS to download its speech model, for minutes,
        // and nobody has to stand there for that (0094).
        .task(id: transcribing) {
            isSlow = false
            guard transcribing, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { isSlow = true }
        }
        .task { start() }
        #if DEBUG
        .onChange(of: previewStep) { _, step in if let step { take(step) } }
        #endif
        // The save net (0087): a reflection can be REPLACED from outside —
        // another question arriving while this screen is up swaps the cover's
        // item — and an item swap runs none of this screen's exits. Words
        // already typed are real; write them on the way out. Words still being
        // transcribed follow when they arrive (0094). A recording still
        // running is the honest limitation: it cannot be rescued into a dying
        // view, so the hardware is stopped, the recording flag cleared (a
        // still-warming start reads it and cleans itself up instead of
        // installing an ownerless recording), and the recorder released rather
        // than left claimed. Rare, because leaving the app ends a recording
        // before any other app can bring a question. The net is inert on every
        // ordinary exit (`finish` sets `dismissed` first).
        .onAppear { isReplaced = false }
        .onDisappear {
            isReplaced = true
            guard !dismissed else { return }
            isRecording = false
            discardLiveRecording()
            saveContent()
            recorder.release()
        }
    }

    // MARK: Header

    /// The wordmark and nothing else. A ✕ stood opposite it until 0094: it
    /// closed the question without going on to the app, people took it for
    /// Skip, and swiping up already leaves.
    private var header: some View {
        HStack(spacing: 6) {
            // The real mark, at last — `rectangle.portrait` was the stand-in
            // for it. Pinned: art sized to the wordmark beside it, not text,
            // so it does not grow with Dynamic Type and unbalance the pair.
            MirrorMark(height: 14)
            Text("Impulse Mirror")
                .font(.amCaption.weight(.semibold))
                // A name does not wrap, and a second line would come out of
                // the question's room.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .foregroundStyle(Tokens.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.gutter)
        .padding(.top, 8)
    }

    // MARK: Question (fixed at top)

    private var promptBlock: some View {
        // 0090 — one source (`QuickReflectionCopy`): the Minimal style's
        // notification asks this same question, and two copies of a question
        // is how a product ends up with two questions.
        Text(reflectionMode == .afterClosing
             ? QuickReflectionCopy.closePrompt(app: target.displayName)
             : QuickReflectionCopy.prompt(app: target.displayName))
            .font(.amHeadline)
            .tracking(-0.4)
            .lineSpacing(3)
            .foregroundStyle(Tokens.textPrimary.opacity(0.75))
            // It takes the room it needs, up to what the buttons and a line of
            // the answer leave it. Past that it shrinks: at the largest text
            // sizes on a small phone it used to push Skip off the bottom
            // (0094).
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity, alignment: .leading)   // hug the gutter, wrap at it
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, 34)
            .layoutPriority(1)
    }

    // MARK: Post-save confirmation (replaces the prompt + editor once saved)

    private var reachHeadline: String {
        // Only today's reaches are counted here. The session question's row is
        // not one (0087 review), and a question that straddles midnight would
        // read "0 times today" on the very screen confirming the reflection.
        // Nor is "Write a Reflection" (0094): "you've reached for it" answers
        // something they did not do. Say what happened instead — and only
        // what happened: an empty save reaches this screen too, and it saved
        // nothing. And no count on a day without a reach: the one a notification
        // brings up can be from before midnight.
        if !exits.counts(reachesToday: reachCountToday) {
            return loggedReach?.reflection == nil
                ? "All done."
                : "Saved to your \(MirrorName.afterArticle(target.displayName)) mirror."
        }
        let app = target.displayName
        return "You've reached for \(app) \(DayPhrase.times(reachCountToday, after: app)) today."
    }

    private var savedConfirmation: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The words scroll and the buttons stay (0094): at the largest text
            // sizes the words pushed the last way out off the bottom.
            GeometryReader { room in
                ScrollView {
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

                        CooldownConfirmation(target: target, surface: surface)

                        Spacer(minLength: Tokens.Space.l)

                        if openFailed { openFailedNote }
                    }
                    .frame(minHeight: room.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                // When it does not all fit, the note is the news.
                .defaultScrollAnchor(openFailed ? .bottom : .top)
            }

            // ActionStack owns the invariant: secondary above primary, so the
            // ink capsule lands on the exact same pixels here as "Save
            // Reflection" did on the screen before. One capsule for both
            // endings, so a failed open changes its word and moves nothing.
            ActionStack {
                if exits.offersMirror { mirrorLink }
                PrimaryAction(exits.ending.title(app: target.displayName)) { press(exits.ending) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var mirrorLink: some View {
        SecondaryAction("See your \(MirrorName.afterArticle(target.displayName)) mirror") { seeMirror() }
    }

    /// Shown above the buttons once a scheme has failed to open anything.
    ///
    /// It takes the blame, because a stale scheme is our fault essentially every
    /// time, and it says the words are safe, because that is the thing a person
    /// would actually worry about at this moment. The capsule below it, which
    /// just failed to open the app, says Done instead (0094): it used to give
    /// way to this note, back when the header had a ✕ to leave by.
    private var openFailedNote: some View {
        // "Your reflection is saved" only when there is one: on a wordless
        // skip the reassurance would be about something that does not exist.
        Text(loggedReach?.reflection == nil
             ? "We couldn't open \(target.displayName)."
             : "We couldn't open \(target.displayName). Your reflection is saved.")
            .font(.amBody)
            // Full ink. In the ghosts' grey it read as a second link, sitting
            // right above the real one.
            .foregroundStyle(Tokens.textPrimary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.m)   // the ActionStack's own gap, just above it
            .accessibilityAddTraits(.isStaticText)
    }

    // MARK: The flexible middle — answer scroll (with words) or the centered hero

    /// **No recording state may swap the field out.** Unmounting a focused
    /// `TextEditor` resigns first responder, which drops the keyboard, which
    /// clears `typing`, which clears `showField` — and the whole row you were
    /// recording in collapses back to the hero mic. The recording state used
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

    /// Tapping the question or the quiet space under it starts typing (0094):
    /// the keyboard button is a small thing to have to find.
    ///
    /// An overlay, and only while the screen is idle, so it never stands over
    /// the field and never touches what holds it. It stops short of the
    /// footer, because the mic starts right there and a near miss on the mic
    /// must not raise a keyboard, and of the header, where a thumb may still
    /// go looking for the ✕. Hidden from VoiceOver and Full Keyboard Access,
    /// which already have "Type instead".
    @ViewBuilder
    private var emptySpace: some View {
        if exits.typesOnTap {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { raiseKeyboard() }
                .accessibilityHidden(true)
                .padding(.vertical, Tokens.Space.l)
        }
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
            // route. Recording never disables it; nobody is typing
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
            .frame(minHeight: answerLine + 16)   // TextEditor insets text 8pt above and below
            // TextEditor insets its text ~5pt; nudge so it lines up with the 28pt gutter.
            .padding(.horizontal, Tokens.gutter - 5)   // TextEditor insets text ~5pt
            .padding(.top, 6)
            .padding(.bottom, 12)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(QuickReflectionCopy.placeholder)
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
            // The meter lives here, above the disc.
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
    /// Recording empties the screen (0068): while a recording is running, the
    /// two flankers go. They fade with `.opacity`, **never** with an `if` —
    /// removing them from the hierarchy re-centres this `HStack` and slides
    /// the disc away from where the stop tap expects it.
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
        TapToSpeakMic(diameter: 104, glyphSize: 32,
                      isRecording: isRecording,
                      onTap: toggleRecording)
    }

    // MARK: Footer — recording controls, or the accessory row + action

    /// Note which branch a recording takes: the same one as the main state, so
    /// `heroRow` (and the mic button inside it) is never rebuilt mid-session.
    /// The only wholesale swap left is `transcribing`, and by then the stop
    /// tap has already landed.
    ///
    /// When the words are slow to come, the confirmation's two ways on turn up
    /// under the wait (0094). Their room is kept from the start, so nothing
    /// moves when they do.
    private var footer: some View {
        ActionStack {
            if transcribing {
                Text("Transcribing…")
                    .font(.amLabel)
                    .foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                if exits.offersMirror {
                    mirrorLink
                        .opacity(isSlow ? 1 : 0)
                        .allowsHitTesting(isSlow)
                        .accessibilityHidden(!isSlow)
                }
            } else {
                accessoryRow
            }
            actionSlot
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
    /// Keyed on `showField` alone, not on `isMain` (0068). A recording renders
    /// through here too, and it must land in the same branch as the state it
    /// started from, or the mic is torn down and rebuilt mid-session.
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
            // entering a recording never rebuilds the button mid-session.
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
    /// It does NOT grow while recording, though that read well as a
    /// mock-up. Animating `diameter` glides the circle but the glyph is a
    /// symbol at a point size, and a symbol re-rasterises at discrete sizes
    /// rather than interpolating — so the ink inside stepped while the sand
    /// around it slid, on top of the replace transition and the 1.04
    /// recording scale already firing on the same state change. Growing it smoothly
    /// would mean `scaleEffect` on the whole disc, which is a different
    /// argument to have than the one this was worth.
    private var smallMic: some View {
        TapToSpeakMic(diameter: 44, glyphSize: 18,
                      isRecording: isRecording,
                      onTap: toggleRecording)
    }

    /// The primary slot. Every occupant keeps `Tokens.primaryHeight`, blank
    /// included, so nothing above it reflows when a recording begins and the
    /// disc never slides out from under the tap that started one.
    ///
    /// The after-closing question used to leave this empty instead (0087,
    /// Ananta): it had no Skip, because the header had a ✕. Without the ✕ it
    /// needs the Skip, and holds the same height as every other mode (0094).
    private var actionSlot: some View {
        let action = exits.action
        let title = action.title(app: target.displayName)
        return Group {
            switch action {
            // The ghosts, muted grey. They occupy the primary slot (they morph
            // into Save in place), so they keep that slot's height.
            case .skipAndOpen, .skip, .cancel, .open, .done:
                SecondaryAction(title, height: Tokens.primaryHeight) { press(action) }
            // Keyboard raised (or words already present): the full solid ink
            // capsule, enabled even with nothing typed — no dimmed in-between.
            // Tapping it commits whatever's there, even nothing, and shows the
            // confirmation. The one exception is a recording: with the
            // keyboard up, Save stays put and goes inert rather than
            // vanishing, because an empty gap under the row read as something
            // having broken.
            case .save(let enabled):
                PrimaryAction(title) { press(action) }
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : 0.4)
            case .blank:
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: Tokens.primaryHeight)
            }
        }
        .id(action)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: showField)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isRecording)
    }

    /// A note about the last few seconds, shown in the slot the Skip ghost
    /// vacates. The meter above the disc and the disc's own glyph carry the
    /// recording story; this exists only for the one outcome the screen
    /// cannot show by itself.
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

    // MARK: Actions

    private func press(_ action: ReflectionExits.Action) {
        switch action {
        case .skipAndOpen:           skipAndOpen()
        case .open:                  openTarget()
        case .skip, .cancel, .done:  closeToMirror()
        case .save:                  save()
        case .blank:                 break
        }
    }

    /// The keyboard toggle / tapping the empty space: reveal the field, then focus
    /// it. The field is inserted this update, so focus on the next runloop when its
    /// responder exists (setting focus on a not-yet-mounted field is dropped).
    private func raiseKeyboard() {
        typing = true
        DispatchQueue.main.async { fieldFocused = true }
    }

    /// The swipe down. Dropping focus is what ends `typing`, through
    /// `onChange(of: fieldFocused)` — unless focus never landed, when there is
    /// no change to hear and the empty field would stay up for good.
    private func lowerKeyboard() {
        if fieldFocused { fieldFocused = false } else { typing = false }
    }

    // MARK: The guided drawer (0071)

    /// Open the drawer. Drops the keyboard first, for the reason a keyboard
    /// drops when another input surface takes its place: two of them stacked
    /// would leave the drawer somewhere above the middle of the screen with
    /// the field hidden behind both.
    ///
    /// Refused while the mic is open, through the transcription gap
    /// included: a screen rearranging itself around a live recording is how
    /// spoken words get lost. Nothing is denied for long — every recording
    /// resolves on its own.
    private func openGuided() {
        guard !micIsOpen, guided == nil else { return }
        fieldFocused = false
        typing = false
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
            guided = GuidedAnswers(script: script)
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
        usedGuided = true   // not at the tap: "Something else" writes nothing (0094)
    }

    private func start() {
        guard !started else { return }
        started = true
        logInterception()
        // Off the main thread, and nothing here touches the audio session:
        // that raced `start()` and broke the first tap (0068). Only the
        // permission read and the taptic engine are warmed, both of which are
        // first-touch costs the tap should not pay.
        Haptics.prepare()
        recorder.prepareForUse()
        // No auto-focus: the reflection lands calmer without the keyboard animating
        // up over the intercept. The keyboard toggle or a tap on the empty space
        // raises it.
        #if DEBUG
        if let previewStep { take(previewStep) }
        #endif
    }

    /// Log the interception the moment the screen shows — a reach counts even if the
    /// user taps nothing (locks the phone, swipes home). The reach is the whole
    /// record; what happens after is deliberately not tracked (0054).
    ///
    /// 0090 — unless this screen was handed one. A notification's reach is
    /// written when it is posted, so a tap-through adopts that row
    /// and writes its words onto it; minting here would count one open twice.
    /// A row that has since vanished (the mirror was removed while the
    /// question sat in Notification Center) falls through to the mint, which
    /// is the same graceful path a stale notification always had.
    private func logInterception() {
        guard loggedReach == nil else { return }
        if let adoptedReachId {
            if let existing = fetchReach(adoptedReachId) {
                loggedReach = existing
                return
            }
            // Handed a row that is gone: the words the user is about to write
            // are real, the open they were about is already recorded (or was
            // deleted from the journal), and minting a counted reach here
            // would add an open that never happened (review, 2026-09-07). So
            // the row becomes journaling — `manual` is never counted
            // (`MirrorStats.reaches`) — and nothing is lost but the link.
            let orphan = Reach(target: target, at: startedAt,
                               surface: Surface.manual.rawValue, intercepted: true)
            ctx.insert(orphan); loggedReach = orphan
            try? ctx.save()
            return
        }
        let r = Reach(target: target, at: startedAt, surface: surface,
                      intercepted: true)
        ctx.insert(r); loggedReach = r
        try? ctx.save()
    }

    private func fetchReach(_ id: UUID) -> Reach? {
        var d = FetchDescriptor<Reach>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? ctx.fetch(d))?.first
    }

    /// Write the words onto the reach. Idempotent; never touches the reach's
    /// identity. Reflection text lives here and nowhere else (0045).
    ///
    /// Words it has from anywhere else stay, and the ones given here go after
    /// them (0094). What is given here can be taken back here, as ever.
    private func saveContent() {
        guard let r = loggedReach else { return }
        if let words = r.reflection, !words.isEmpty, words != written {
            earlier = (words, r.inputMethod)
        }
        var label = hasText ? trimmed : nil
        var method = label == nil ? nil : inputMethod
        if let earlier {
            let isSame = label == nil || method == earlier.method
            method = isSame ? earlier.method : InputMethod.mixed.rawValue
            label = [earlier.words, label].compactMap { $0 }.joined(separator: " ")
        }
        r.reflection = label
        r.inputMethod = method
        written = label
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
        // Not twice. The question stands until the app has come forward, so a
        // double tap reaches it, and by the time iOS answers the second one we
        // are in the background and the answer is no: a failure shown and
        // recorded for an app that did open (0094).
        guard !isOpeningApp, !hasOpenedApp else { return }
        saveContent()
        RetriggerGuard.stamp(target.id)   // so the echo re-fire slides through silently
        guard target.canDeepLink, let url = URL(string: target.urlScheme) else {
            // No scheme (or the Mac): nothing to launch, and nothing failed —
            // we never attempted it, so this is not a `targetOpenFailed`. The
            // reach stands on its own (0054: whether it opened is not tracked).
            finish()
            return
        }
        isOpeningApp = true   // this background is the app opening, not them leaving
        launch(url) { opened in
            isOpeningApp = false
            guard opened else {
                // The app is on the device's side of this record: `app:` is
                // written to the local ledger only, never transmitted.
                // Universal links get their own code (0088): their refusal can
                // mean "user disabled links for this domain", which is not
                // drift and must not pollute the drift rate. Classified
                // through the same predicate the launcher branches on.
                let code: FailureCode = SchemeRegistry.isUniversalLink(target.urlScheme)
                    ? .universalLinkOpenFailed : .targetOpenFailed
                FailureLog.shared.record(code,
                                         app: AppCode(displayName: target.displayName))
                // Deliberately NOT finish(). Dismissing after a failed open
                // drops the user somewhere with no explanation, which is the
                // confusion this whole path exists to fix.
                //
                // And deliberately landing on the confirmation screen: the
                // failure note renders THERE, so from "Skip & Open" — where
                // the user is still on the entry screen, which has no place
                // for it — a failed open used to visibly do nothing at all
                // (found by 0061's device check, 2026-08-06). Routing to the
                // confirmation is one failure UI for both paths, with the
                // mirror link and Done as exits.
                reachCountToday = countReachesToday()
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
                    saved = true
                    openFailed = true
                }
                return
            }
            #if os(iOS)
            if !isAway { hasOpenedApp = true; return }
            #endif
            finish()
        }
    }

    /// "See your … mirror": don't open the app — land on *this* app's mirror.
    /// Route first, then close; the home screen pushes the mirror once the cover drops.
    private func seeMirror() {
        MirrorRouter.shared.show(target.id)
        closeToMirror()
    }

    /// Out, without opening anything: keep the words, and arm the window so if
    /// they slip into the app moments later anyway, it reads as this same reach
    /// rather than re-prompting. Skip, Cancel, Done and the mirror link all end
    /// here, and so does leaving the app (0094).
    ///
    /// Armed only when a reach was being asked about. Not after closing (0087)
    /// and not for "Write a Reflection" (0094): there is no live reach to
    /// shield, and arming the OPEN side's window here would make the next real
    /// open within it read as a cooldown echo — swallowing the reach row that
    /// open should mint.
    private func closeToMirror() {
        guard !isOver else { return }
        discardLiveRecording()
        saveContent()
        if isStillTheReach { RetriggerGuard.stamp(target.id) }
        finish()
    }

    /// They went on to the app, or home, or locked the phone (0094). Close what
    /// has nothing in it to come back to. Otherwise put the words on the reach
    /// now: the screen waits for them, but iOS may end the app before they
    /// return, and until this moment the words were only on the screen. And arm
    /// the window as closing does: an answer and back to the app is one reach.
    /// Not for a question nobody has seen, which is only arriving.
    private func leave() {
        guard !isOver else { return }
        if hasOpenedApp {
            finish()   // saved and stamped on the way out, in `openTarget`
        } else if exits.closesOnLeaving {
            closeToMirror()
        } else {
            saveContent()   // without words too: they may have taken some back
            if seenAt != nil, isStillTheReach { RetriggerGuard.stamp(target.id) }
        }
    }

    /// Whether going into the app from here is still the reach this asks about,
    /// so that the window is armed on the way out. It is for as long as they
    /// write. But the question waits, and somebody who comes back to it hours
    /// later is not on their way into the app any more, however often they
    /// leave it and come back from then on (0094).
    private var isStillTheReach: Bool {
        guard occasion.isReach, !isOld else { return false }
        guard let seenAt else { return true }   // the Mac's panel is never told
        // Words that arrive while they are gone. It was armed as they left.
        if let leftAt, leftAt > seenAt { return false }
        let last = leftAt ?? loggedReach?.at ?? startedAt
        let limit = fromNotification && leftAt == nil ? RetriggerGuard.longestStay : RetriggerGuard.longestReach
        return seenAt.timeIntervalSince(last) < limit
    }

    private func finish() {
        guard !isOver else { return }
        dismissed = true
        recorder.release()   // hand the mic back, and let their audio resume
        onFinish()
    }

    // MARK: Recording

    /// The mic: tap to start, tap the same disc again to stop. The stop flow
    /// used to hand off to a ✕/✓ pair; the button simply becomes a stop button
    /// instead, so the screen never rearranges itself around a recording.
    ///
    /// The start takes `isRecording` **before** awaiting the recorder, for two
    /// reasons. It is the feedback (the disc becomes a stop button and the dots
    /// appear, rather than a second of nothing while the microphone opens —
    /// **nothing is allowed to gate this**, not a framework call, not a
    /// permission read: `start()` sorts out permission itself, and if it comes
    /// back empty-handed the recording is withdrawn below). And it is what
    /// makes a second tap land on the stop branch instead of starting a rival
    /// recording: two starts in flight both assign `recordingRel`, and the
    /// superseded one assigns nil, so whichever finished last decided whether
    /// there was a file — a stop button with nothing behind it if that went
    /// the wrong way.
    ///
    /// Deliberately does NOT touch the keyboard. Dropping focus with no words
    /// typed clears `typing`, which clears `showField`, which swaps the
    /// compose row out for the hero mic mid-recording; with words it merely
    /// steals the keyboard. Neither was asked for; the recording is not a
    /// reason to stop editing.
    private func toggleRecording() {
        guard !transcribing else { return }
        if isRecording { stopRecording(); return }
        noticeTask?.cancel()
        nothingHeard = false   // a new attempt supersedes the last one's verdict
        isRecording = true
        Haptics.impact(.rigid)
        startTask = Task {
            // `start()` asks for permission itself now, so this does not.
            let rel = await startRecording()
            // Ended while the microphone was still opening (the stop tap, the
            // scene phase, the screen going away). Do not install a recording
            // nobody is waiting for. With no file it is not ours to stop: the
            // recorder has gone to another question (0094).
            guard isRecording else {
                if let rel {
                    _ = recorder.stop()
                    try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
                }
                return
            }
            recordingRel = rel
            guard rel != nil else { isRecording = false; return }   // refused; do not pretend
            // The third beat. Opening the mic is slow enough to need its own
            // "now" — the haptic on the tap said it landed, the dots said we
            // were working, and this says the microphone is finally hearing
            // you. Lighter than the tap, because it confirms rather than
            // announces. Skipped when a stop is already latched: "finally
            // hearing you" is the wrong message while the session is ending.
            if !transcribing { Haptics.impact(.light) }
        }
    }

    /// The stop tap. It latches `transcribing` **synchronously**, before
    /// awaiting the in-flight start, for two reasons. It is the feedback: a
    /// stop tap during the warm-up second used to change nothing on screen
    /// until the microphone finished opening, which read as a missed tap. And
    /// it is the re-entry guard: without it every extra tap in that gap queued
    /// another `confirmRecording`, and the second one cleared `transcribing`
    /// while the first's transcription was still in flight — bringing Skip back
    /// and re-arming the mic over a transcript that had not landed yet.
    ///
    /// The wait itself matters most on the very first recording, where opening
    /// the microphone can outlast a quick tap-tap: resolving without it would
    /// stop a recording that had not started and throw away the words.
    ///
    /// Leaving the app ends a recording too, and nobody has to wait for slow
    /// words (0094). Either way they are still to be written down when iOS would
    /// stop us, so it is asked for the time first, while we are still running.
    private func stopRecording() {
        let written = holdOpen()
        // Register before waiting for the microphone. A slow start can
        // outlive the screen just as a slow transcript can.
        let keep = loggedReach.map { JournalWords.beginTranscript(for: $0.id) }
        transcribing = true
        Haptics.impact(.soft)
        Task {
            await startTask?.value
            await confirmRecording(keep: keep)
            written()
        }
    }

    /// Stop, then transcribe the file into the field. Every resolution is this
    /// one now: there is no discard-by-gesture, only leaving the screen.
    ///
    /// If they left in the middle of it, leaving is settled here instead, once
    /// it is known whether there were words (0094).
    private func confirmRecording(keep: (@MainActor () -> Bool)?) async {
        isRecording = false
        guard let rel = recordingRel else {
            _ = keep?()
            // It never got going, so there is nothing to stop. Whatever may be
            // recording by now is another question's (0094).
            transcribing = false
            if isAway { leave() }
            return
        }
        _ = recorder.stop()
        recordingRel = nil
        transcribing = true
        let url = JournalRecorder.url(forRelPath: rel)
        defer { try? FileManager.default.removeItem(at: url) }
        let text = await transcribe(url)
        transcribing = false
        guard keep?() != false else { return }
        if text == nil || text?.isEmpty == true { reportNothingHeard() }
        if let text, !text.isEmpty {
            ignoreNextDraftChange = true   // this draft edit is transcription, not typing
            draft = draft.isEmpty ? text : "\(draft) \(text)"
            usedVoice = true
            // Leave the keyboard down — the transcript shows under the prompt and
            // the words are already captured; no need to jump into editing.
            //
            // Written down at once (0094). They may have gone on without
            // waiting, or another question may have taken the screen, and
            // then nothing after this would do it.
            saveContent()
        }
        if isAway { leave() }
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
        isRecording = false
    }

    private func deleteRecordingFile() {
        if let rel = recordingRel {
            try? FileManager.default.removeItem(at: JournalRecorder.url(forRelPath: rel))
        }
    }

    #if DEBUG
    /// The states of this screen are private and most of them are a tap away,
    /// so a launch argument or a test asks for the tap (0094):
    /// `-previewFirstReflection -previewStep type`.
    enum PreviewStep: String {
        case tapEmptySpace, type, answer, quickReflect, somethingElse
        case record, transcribe, save, open, skip, doubleSkip

        static var launchArgument: PreviewStep? {
            let args = ProcessInfo.processInfo.arguments
            return args.firstIndex(of: "-previewStep")
                .flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
                .flatMap(PreviewStep.init(rawValue:))
        }
    }

    private func take(_ step: PreviewStep) {
        let words = "bored, waiting for the kettle"
        if step != .answer { closeGuided() }   // it stands in front of all the others
        switch step {
        case .tapEmptySpace: raiseKeyboard()
        case .type:          raiseKeyboard(); draft = words
        case .answer:        chooseGuided(0)   // like a finger, nothing unless the drawer is up
        case .quickReflect:  openGuided(); chooseGuided(0)
        case .somethingElse: openGuided(); chooseGuided(4)
        case .record:        toggleRecording()
        case .transcribe:    transcribing = true
        case .save:          draft = words; save()
        case .open:          draft = words; save(); openTarget()
        case .skip:          press(exits.action)
        case .doubleSkip:    press(exits.action); press(exits.action)
        }
    }
    #endif
}

private extension View {
    /// Recording empties the screen (0068). Everything that is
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
            .motion(Motion.response, value: recording)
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
    ///
    /// Retuned 2026-09-03 (Ananta): 0.35/0.12 over-corrected the judder and
    /// the meter fell behind the voice — the slow release meant a word still
    /// hung on screen ~0.6s after it ended. At 30Hz these reach 90% of a rise
    /// in ~three frames and let a word go in ~a third of a second; the
    /// fractional per-segment lighting below is what keeps that from
    /// juddering, not the filter alone.
    private static let attack: CGFloat = 0.55
    private static let release: CGFloat = 0.22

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

#if DEBUG
extension QuickReflectionView {
    /// The screen as a save leaves it, which is otherwise a tap away (0094).
    init(savedFor target: Target, reachesToday: Int) {
        self.init(target: target, startedAt: Date(), onFinish: {})
        _saved = State(initialValue: true)
        _reachCountToday = State(initialValue: reachesToday)
    }
}
#endif
