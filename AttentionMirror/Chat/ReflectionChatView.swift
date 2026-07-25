import SwiftUI
import SwiftData

/// The conversational reflection surface (0018) — the chat replacement for
/// `ReflectionView`. You answer "why are you reaching for <app>?" by tapping a
/// reason chip, typing a diary line, or **holding the mic** to speak; an
/// introspection **engine** (Apple Intelligence when available, a scripted floor
/// otherwise — 0020) then helps you dig deeper if you want. Every turn keeps the
/// full menu of agency in reach: **open**, **go deeper**, a **60-second breather**,
/// or **put it down**.
///
/// It is a presentation + capture layer: the data of record is still the `Attempt`
/// (upserted as the session resolves) and the `JournalEntry` (voice / long text).
/// The per-app `ChatMessage` thread is the diary you can scroll back through.
struct ReflectionChatView: View {
    let target: Target
    let startedAt: Date
    var surface: String = "appIntent"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]

    // awaitingScheme: a custom app with no URL scheme was "opened" — the chat offers
    // to take a pasted scheme, save it, and launch the app with it.
    private enum Phase { case awaitingReason, conversing, closing, resting, awaitingScheme }

    /// An immutable snapshot of the chat at a moment it handed control to the user —
    /// a question with chips, a probe card, or the graceful close (0026). Captured on
    /// every such yield; `rewind()` pops one to walk the "form" backward. Pure value
    /// type (ids + counts, no model objects) so it can't drift from the store.
    private struct Checkpoint: Identifiable {
        let id = UUID()
        let boundaryMessageId: UUID     // last message that survives this checkpoint
        let enginePath: [String]        // DialogueTreeEngine.restore(path:)
        let hadEngine: Bool             // false at the reason prompt (engine not built yet)
        let convoStep: Int
        let convoHistory: [String]
        let lastSuggestedReplies: [String]
        let canDeepen: Bool
        let phase: Phase
        let pendingReasonLabel: String?
        let pendingCanonicalKey: String?
        let activeProbeId: String?      // non-nil ⇒ re-pop this card on return
        let activeProbeIsTreeNode: Bool
        let probeQueueIds: [String]     // remaining pre-tree interludes
        let feeling: String?
        let feelingAsked: Bool
        // Unwind anchors — delete rows / truncate arrays past these counts:
        let signalCount: Int            // sessionSignals.count at this checkpoint
        let probesShownCount: Int
    }

    @State private var messages: [ChatMessage] = []
    @State private var suggestions: [ReasonSuggestion] = []   // per-app ranked chips (0019)
    @State private var phase: Phase = .awaitingReason
    @State private var thinking = false

    // The introspection engine + its running state. After 0024 there's one engine —
    // a `DialogueTreeEngine` walking a tree chosen by `DialogueDirector` once the
    // reason is named (so it's created in `answer`, not at conversation start).
    @State private var engine: DialogueTreeEngine?
    @State private var recentAttempts: [Attempt] = []   // last few, to pick the tree from history (0024)
    @State private var sessionSeed: UInt64 = 0          // per-session: tree shuffle + phrasing variation
    @State private var convoStep = 0
    @State private var convoHistory: [String] = []
    @State private var lastSuggestedReplies: [String] = []
    @State private var canDeepen = true
    @State private var generationTask: Task<Void, Never>?
    @State private var breatherActive = false
    @State private var breatherUsed = false             // don't re-offer a breather once taken this session
    @State private var harnessArmActive = false         // 0029 — inline pull-out offer from a harness.arm node
    @State private var showHarnessArmSheet = false
    @State private var feeling: String?                 // optional mood marked at close (0024)
    @State private var feelingPromptActive = false
    @State private var feelingAsked = false

    // Probe modules (0025): the active inline card, the scheduled interlude queue,
    // and the session's captured signals (linked to the Attempt when it resolves).
    @State private var activeProbe: Probe?
    @State private var activeProbeIsTreeNode = false
    @State private var probeQueue: [Probe] = []
    @State private var probesShown: [String] = []
    @State private var sessionSignals: [StateSignal] = []
    @State private var recentSignals: [StateSignal] = []
    @State private var firstReason: String?             // deferred first tree turn (after interludes)

    // Rewind (0026): a checkpoint per user-yield, so Back can walk the chat backward
    // like a form. `journalEntryByMessage` lets an undo also delete the JournalEntry /
    // audio a rewound long-text or voice turn created (hard-delete — B1 in 0026).
    @State private var checkpoints: [Checkpoint] = []
    @State private var journalEntryByMessage: [UUID: JournalEntry] = [:]

    @State private var viewportHeight: CGFloat = 0    // transcript viewport; bottom-aligns short threads (0023)

    // Haptics (0030). `.sensoryFeedback` fires only when its trigger *changes*, so we
    // bump a counter per event rather than binding to a state flag — a chip replaces
    // itself the instant you tap (no lingering selection to observe), and a constant
    // trigger silently never fires. Not gated on Reduce Motion (haptics ≠ motion); the
    // system's *System Haptics* setting governs, honored by `.sensoryFeedback` for free.
    @State private var pickTick = 0     // .selection — a light "picked from the menu" tick
    @State private var commitTick = 0   // .success   — the celebrated "put it down" / commit

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var recordStatus = ""

    @State private var showPauseSheet = false   // 0035 — the header's zzz drawer
    @State private var pendingSnooze: PausePreset?   // picked in the sheet, run on its dismiss

    @State private var pendingReasonLabel: String?
    @State private var pendingCanonicalKey: String?
    @State private var loggedAttempt: Attempt?   // upserted as the session resolves
    @State private var dismissed = false
    @State private var started = false

    /// Onboarding's demo runs the real UI but logs nothing and never leaves the
    /// app (0011) — so the demo doesn't pollute the mirror or deep-link away.
    private var isDemo: Bool { surface == "onboardingDemo" }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            transcript
        }
        .background(Color.platformBackground)
        // The recommendation dock + input bar share one space-reserving bottom bar
        // (0023): every chip — including the "fixed" ones — pushes the transcript
        // up, and the chat scrolls translucently beneath rather than rendering
        // underneath the recommendations.
        .floatingBottomBar {
            VStack(spacing: 8) {
                RecommendationDock(chips: chips, compact: fieldFocused, onChip: handleChip)
                ChatInputBar(
                    draft: $draft,
                    isRecording: recorder.isRecording,
                    recordHint: recordStatus.isEmpty ? "Recording… release to send" : recordStatus,
                    fieldFocused: $fieldFocused,
                    onSend: send,
                    onHoldStart: startHold,
                    onHoldEnd: endHold
                )
            }
        }
        .onPreferenceChange(TranscriptHeightKey.self) { viewportHeight = $0 }
        // 0030 — a light tick when you pick from the menu; the success pattern reserved
        // for a commit (put it down). Open deliberately triggers neither (see handleChip).
        .sensoryFeedback(.selection, trigger: pickTick)
        .sensoryFeedback(.success, trigger: commitTick)
        .task { await startConversation() }
        .sheet(isPresented: $showHarnessArmSheet) {
            ArmHarnessSheet(
                appName: target.displayName,
                suggestedMinutes: HarnessSettings.shared.suggestedMinutes(for: target.id),
                opensApp: false,
                onArm: { minutes in harnessArmed(minutes) },
                onCancel: { showHarnessArmSheet = false })
        }
    }

    // MARK: Layout

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: target.sfSymbol)
            Text(target.displayName)
                .font(.system(.headline, design: .rounded).weight(.semibold))
            Spacer()
            // 0035 — pause interceptions for a while. The word, not a glyph: zzz read
            // as "snooze this reflection, it'll come back", when the feature is a
            // do-not-disturb window. Hidden in the demo, where arming a real pause
            // would silently disable the actual product.
            if !isDemo {
                Button { showPauseSheet = true } label: {
                    Text("Pause")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(height: 44)              // a full-size hit target
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause Attention Mirror")
                // Run the pick in onDismiss, after the sheet is fully gone: snooze
                // may deep-link out and tear down this whole reflection cover, which
                // must not race the sheet's own dismissal.
                .sheet(isPresented: $showPauseSheet, onDismiss: {
                    if let preset = pendingSnooze { pendingSnooze = nil; snooze(preset) }
                }) {
                    PauseOptionsSheet { pendingSnooze = $0 }
                }
            }
            Button { closeChat() } label: {
                Image(systemName: "xmark")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Full-width transcript (0023): a plain lazy stack, no flow-around
                // exclusion. The dock reserves its own space below, so messages
                // simply rest above it (and scroll translucently beneath). Short
                // threads bottom-align to the measured viewport so the latest turn
                // sits just above the dock instead of clinging to the top.
                LazyVStack(spacing: 8) {
                    ForEach(messages, id: \.id) { msg in
                        MessageBubble(
                            message: msg,
                            canRewind: canRewind,
                            showRewindHint: canRewind && msg.id == latestUserMessageId,
                            onRewind: { rewind(toAnswer: msg) }
                        ).id(msg.id)
                    }
                    if thinking { TypingIndicator().id("thinking") }
                    if breatherActive { BreatherCard(onEnd: breatherEnded).id("breather") }
                    if harnessArmActive {
                        HarnessArmCard(onSet: { showHarnessArmSheet = true }, onDismiss: harnessArmDismissed)
                            .id("harnessArm")
                    }
                    if feelingPromptActive { FeelingRow(onPick: pickFeeling, onSkip: skipFeeling).id("feeling") }
                    if let probe = activeProbe {
                        ProbeCard(probe: probe, onAnswer: probeAnswered, onSkip: probeSkipped).id("probe")
                    }
                    Color.clear.frame(height: 1).id("bottom")   // scrollTo target
                }
                .frame(minHeight: viewportHeight, alignment: .bottom)
                .padding(.horizontal)
                .padding(.top, 8)
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: TranscriptHeightKey.self, value: g.size.height)
            })
            .defaultScrollAnchor(.bottom)
            .softBottomScrollEdge()
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in scrollToEnd(proxy) }
            .onChange(of: thinking) { _, _ in scrollToEnd(proxy) }
            .onChange(of: breatherActive) { _, _ in scrollToEnd(proxy) }
            .onChange(of: harnessArmActive) { _, _ in scrollToEnd(proxy) }
            .onChange(of: feelingPromptActive) { _, _ in scrollToEnd(proxy) }
            .onChange(of: activeProbe?.id) { _, _ in scrollToEnd(proxy) }
            // Showing/hiding the keyboard grows/shrinks the bottom safe area (and the
            // dock switches to its compact cap) — re-pin so the latest turn stays above
            // the input (covers the interactive keyboard-dismiss path).
            .onChange(of: fieldFocused) { _, _ in scrollToEnd(proxy) }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        let go = { proxy.scrollTo("bottom", anchor: .bottom) }
        if reduceMotion { go() } else { withAnimation(.snappy, go) }
    }

    // MARK: Chips

    /// Open is the only ever-present action (the pinned button, bottom right). Every
    /// other chip is generated by the dialogue tree itself — the reason chips at the
    /// start (the tree's entry points) and the current node's own choices while
    /// talking. No synthesized prompts (no Go deeper / breather / put-it-down); a
    /// breather or putting the phone down is whatever the tree leads you to, and ✕ /
    /// locking the phone always ends the session.
    private var openChip: ReplyChip {
        ReplyChip(label: "Open \(target.displayName)", action: .proceed, symbol: "arrow.right")
    }

    /// Whether there's a previous question to step back to (0026). False in the demo,
    /// once the phone's been "put down" (an `Attempt` is written then — see `leave`),
    /// and at the very start (only the reason prompt is on screen).
    private var canRewind: Bool { checkpoints.count > 1 && !isDemo && phase != .resting }

    /// The most recent user answer — the one that shows the "Tap to change" hint (0026).
    private var latestUserMessageId: UUID? {
        messages.last(where: { $0.role == ChatRole.user })?.id
    }

    /// The quiet leading **⤺ Back** pill — a labeled back, not a clever glyph, per
    /// the Typeform lesson that unlabeled nav icons get missed (0026).
    private var backChip: ReplyChip? {
        canRewind ? ReplyChip(label: "Back", action: .rewind, symbol: "arrow.uturn.backward") : nil
    }

    private var chips: [ReplyChip] {
        switch phase {
        case .awaitingReason:
            return reasonChips() + [openChip]
        case .conversing, .closing:
            // The dialogue node's own choices, plus Open — with a leading Back once
            // there's somewhere to return to. Once the tree is exhausted there are no
            // choices, so Back (if any) + Open remain.
            return (backChip.map { [$0] } ?? [])
                + lastSuggestedReplies.map { ReplyChip(label: $0, action: .reply($0)) }
                + [openChip]
        case .resting:
            // No scheme → we can't open it for them, so offer nothing rather than a
            // dead chip (tapping the app's icon sails through on the cooldown).
            guard target.canDeepLink else { return [] }
            return [ReplyChip(label: "Open \(target.displayName) anyway", action: .proceed,
                              symbol: "arrow.right")]
        case .awaitingScheme:
            return [ReplyChip(label: "I'll open it myself", action: .dismiss, symbol: "hand.tap")]
        }
    }

    /// The reason fast path (0019 ranked, capped per 0003). While ranking loads, no
    /// reason chips show, so the user never sees a static order reshuffle.
    private func reasonChips() -> [ReplyChip] {
        let personalize = Personalization.shared
        if !isDemo && personalize.rankSuggestions {
            return suggestions.map { s in
                ReplyChip(label: s.label,
                          action: .reason(label: s.label, canonicalKey: s.canonicalKey),
                          detail: (personalize.showCounts && s.weekCount > 0) ? "· \(s.weekCount) this wk" : nil)
            }
        }
        return reasons.prefix(6).map { r in
            ReplyChip(label: r.label, action: .reason(label: r.label, canonicalKey: r.canonicalKey))
        }
    }

    // MARK: Conversation lifecycle

    private func startConversation() async {
        guard !started else { return }
        started = true
        // Per-session seed: drives the tree shuffle among ties and the phrasing
        // variation pool, so the same reason on the same app stays fresh across visits.
        sessionSeed = UInt64(bitPattern: Int64(startedAt.timeIntervalSinceReferenceDate))
            &+ UInt64(bitPattern: Int64(target.id.hashValue))
        if !isDemo {
            loadHistory()
            loadRecentAttempts()   // the "look at your last selection" input to the director (0024)
            loadRecentSignals()    // recent probe answers, for the scheduler's rotation (0025)
        }
        let stats = await ChatDirector.todayStats(targetId: target.id, container: AppDatabase.shared.container)
        // Rank the reason chips per-app from history (0019), held for the session.
        if !isDemo && Personalization.shared.rankSuggestions {
            let ranked = await ReasonSuggester.rank(
                targetId: target.id, limit: 6,
                seed: SeedData.reasons.map { (label: $0.0, canonical: $0.1) },
                container: AppDatabase.shared.container)
            if reduceMotion { suggestions = ranked }
            else { withAnimation(.snappy) { suggestions = ranked } }
        }
        // The awaits above can outlive a dismissed view: todayStats/rank run their work
        // in Task.detached internally, and awaiting a detached task's value ignores
        // this task's cancellation. So on resume, skip the writes (messages + eager
        // attempt) if the session is already gone.
        if Task.isCancelled { return }
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.statsCard,
                     text: ChatDirector.openingHeadline(target: target, stats: stats),
                     isSensitive: target.isSensitive))
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                     text: ChatDirector.openingQuestion(target: target),
                     isSensitive: target.isSensitive))
        checkpoint()   // 0026 — the reason prompt: the root you can rewind back to
        // Log the reach NOW — an intercept is an attempt even if the user never taps
        // anything (locks the phone, swipes home). resolve() upgrades this same row.
        // Inserted AFTER todayStats above so the headline excludes the current reach.
        logAttemptEagerly()
    }

    /// Insert the session's Attempt the moment the reflection shows, outcome
    /// "attempted" with no reason yet; resolve() fills in the rest.
    private func logAttemptEagerly() {
        guard !isDemo, loggedAttempt == nil else { return }
        let a = Attempt(
            target: target, reasonId: nil, reasonLabel: nil, canonicalKey: nil,
            outcome: Outcome.attempted, startedAt: startedAt,
            secondsToDecide: 0, surface: surface)
        ctx.insert(a)
        loggedAttempt = a
        ctx.saveRecordingFailure()
    }

    /// Load the recent tail of this app's thread so it reads like a diary.
    private func loadHistory() {
        let id = target.id
        let descriptor = FetchDescriptor<ChatMessage>(
            predicate: #Predicate { $0.targetId == id },
            sortBy: [SortDescriptor(\.createdAt)])
        let all = (try? ctx.fetch(descriptor)) ?? []
        messages = Array(all.suffix(40))
    }

    /// The most recent attempts for this app, newest first — the `DialogueDirector`
    /// reads the last one or two to pick the next tree (deeper on repeat, a different
    /// lens than last time). Excludes the silent pass-throughs (paused / cooldown,
    /// 0035): they carry no reason or tree, so counting them as "recent reflections"
    /// would erase the not-just-used / different-lens rotation the director depends on.
    private func loadRecentAttempts() {
        let id = target.id
        let paused = Outcome.paused, cooldown = Outcome.cooldown
        var descriptor = FetchDescriptor<Attempt>(
            predicate: #Predicate { $0.target?.id == id && $0.outcome != paused && $0.outcome != cooldown },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 5
        recentAttempts = (try? ctx.fetch(descriptor)) ?? []
    }

    /// Recent probe answers (any app), newest first — the `ProbeScheduler` rotates
    /// away from what you were just asked (0025).
    private func loadRecentSignals() {
        var descriptor = FetchDescriptor<StateSignal>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 12
        recentSignals = (try? ctx.fetch(descriptor)) ?? []
    }

    /// The momentary state a tree's guards branch on (0027) — the current hour plus the
    /// latest value of each signal (this session's captures override recent history).
    private func currentGuardContext() -> GuardContext {
        var signals: [String: Double] = [:]
        for s in recentSignals.reversed() where s.value != nil { signals[s.key] = s.value }
        for s in sessionSignals where s.value != nil { signals[s.key] = s.value }
        return GuardContext(hour: Calendar.current.component(.hour, from: Date()), signals: signals)
    }

    private func append(_ message: ChatMessage) {
        messages.append(message)
        guard !isDemo else { return }     // demo never persists
        ctx.insert(message)
        ctx.saveRecordingFailure()
    }

    private func appendAssistant(_ text: String, actionKey: String? = nil) {
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                     text: text, actionKey: actionKey, isSensitive: target.isSensitive))
    }

    // MARK: Input — reason (first turn) vs. conversational reply (after)

    private func handleChip(_ action: ChatAction) {
        // Haptics (0030): a light pick-tick for choosing from the menu, the success
        // pattern for the celebrated "put it down" — and, deliberately, nothing for
        // Open (rewarding the open would train the reflex we're here to loosen).
        switch action {
        case .reason(let label, let key): pickTick &+= 1;   chooseReason(label: label, canonicalKey: key)
        case .reply(let text):            pickTick &+= 1;   continueConversation(text)
        case .introspect:                 pickTick &+= 1;   goDeeper()
        case .breather:                   pickTick &+= 1;   showBreather()
        case .rewind:                     pickTick &+= 1;   rewind()
        case .leave:                      commitTick &+= 1; leave()
        case .proceed:                    proceed()
        case .dismiss:                    finish()
        }
    }

    private func chooseReason(label: String, canonicalKey: String) {
        append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                     text: label, isSensitive: target.isSensitive))
        answer(label: label, canonicalKey: canonicalKey)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        fieldFocused = false
        if phase == .awaitingReason {
            let msg = ChatMessage(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                                  text: text, isSensitive: target.isSensitive)
            append(msg)
            journalIfLong(text, for: msg)
            answer(reasonText: text)
        } else if phase == .awaitingScheme {
            submitScheme(text)
        } else {
            continueConversation(text)
        }
    }

    /// First reason named → record it for the eventual `Attempt`, **select the
    /// dialogue tree** from recent history (0024), then open the tree-driven
    /// back-and-forth.
    private func answer(reasonText: String? = nil, label: String? = nil, canonicalKey: String? = nil) {
        pendingReasonLabel = label ?? reasonText
        let key = canonicalKey ?? reasonText.map { CanonicalTagger.tag($0) } ?? "other"
        pendingCanonicalKey = key
        let reason = (reasonText ?? label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Choose-your-own-adventure: pick the entry tree for this reason on this app,
        // biased by the last one or two reflections and lightly shuffled.
        let tree = DialogueDirector.selectTree(appKey: target.appKey, canonicalKey: key,
                                               recent: recentAttempts, seed: sessionSeed)
        // 0027 — pass the phrasing memory so repeats avoid the last-seen wording
        // (skipped in the demo so it can't pollute persisted preferences).
        engine = DialogueTreeEngine(tree: tree, seed: sessionSeed,
                                    memory: isDemo ? nil : DefaultPhrasingMemory.shared)
        convoStep = 0
        convoHistory = reason.isEmpty ? [] : ["Me: \(reason)"]
        phase = .conversing
        if handleDistress(reasonText) { return }
        firstReason = reason.isEmpty ? nil : reason
        beginProbesThenTree(tree: tree)
    }

    // MARK: Probe modules (0025) — weave a different little survey in each session

    /// Schedule 0–2 rotated interlude probes (skipping any signal the tree itself
    /// asks), then run them before the dialogue begins.
    private func beginProbesThenTree(tree: DialogueTree) {
        if !isDemo {
            let settings = ProbeSettings.shared
            let treeKeys = Set(tree.nodes.values.compactMap(\.probe).compactMap { ProbeCatalog.probe($0)?.signalKey })
            var picked = ProbeScheduler.weave(
                recentSignals: recentSignals,
                hour: Calendar.current.component(.hour, from: Date()),
                optedPackIds: settings.optedPackIds,
                spice: settings.spice,
                seed: sessionSeed)
            picked.removeAll { treeKeys.contains($0.signalKey) }   // don't double-ask what the tree asks
            probeQueue = picked
        }
        advanceInterludesOrTree()
    }

    /// Show the next scheduled interlude probe, or — when the queue is empty — start
    /// the dialogue tree.
    private func advanceInterludesOrTree() {
        if !probeQueue.isEmpty {
            activeProbeIsTreeNode = false
            activeProbe = probeQueue.removeFirst()
            checkpoint()   // 0026 — a pre-tree interlude card is a rewindable yield
        } else {
            activeProbe = nil
            runTurn(userText: firstReason)
        }
    }

    private func probeAnswered(_ answer: ProbeAnswer) {
        guard let probe = activeProbe else { return }
        logSignal(probe: probe, answer: answer, skipped: false)
        // Persist the answer as a labeled inline card — the transcript shows *what you
        // logged* ("Energy · 2/5" + a mini meter), not a bare number (0025).
        let label = answer.text ?? answer.value.map { "\(Int($0 * 100))%" } ?? "logged"
        append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.probe,
                     text: label, actionKey: "probe:\(probe.id)", value: answer.value,
                     isSensitive: target.isSensitive))
        if ProbeSettings.shared.writeToHealth, probe.signalKey == "mood", let v = answer.value {
            Task { await StateOfMindBridge.logMood(valence01: v) }
        }
        finishProbe(value: answer.value)
    }

    private func probeSkipped() {
        guard let probe = activeProbe else { return }
        logSignal(probe: probe, answer: nil, skipped: true)
        finishProbe(value: nil)
    }

    /// After a probe is answered or skipped: a tree-node probe value-routes the engine;
    /// an interlude advances the queue (or starts the tree).
    private func finishProbe(value: Double?) {
        let isTree = activeProbeIsTreeNode
        activeProbe = nil
        if isTree { runProbeResolve(value: value) } else { advanceInterludesOrTree() }
    }

    private func logSignal(probe: Probe, answer: ProbeAnswer?, skipped: Bool) {
        probesShown.append(probe.id)
        guard !isDemo else { return }
        let sig = StateSignal(attemptId: loggedAttempt?.id, key: probe.signalKey,
                              value: answer?.value, text: answer?.text,
                              kind: probe.kind.rawValue, packId: probe.packId,
                              status: skipped ? SignalStatus.skipped : SignalStatus.answered)
        ctx.insert(sig); sessionSignals.append(sig)
        for ex in answer?.extras ?? [] {     // e.g. the mood meter's energy dimension
            let e = StateSignal(attemptId: loggedAttempt?.id, key: ex.key, value: ex.value,
                                kind: probe.kind.rawValue, packId: probe.packId)
            ctx.insert(e); sessionSignals.append(e)
        }
        ctx.saveRecordingFailure()
    }

    /// Advance the engine after a tree-node probe — its value picks a value-route.
    private func runProbeResolve(value: Double?) {
        guard let eng = engine else { return }
        eng.guardContext = currentGuardContext()   // 0027 — night/low-energy branches
        let step = convoStep
        generationTask?.cancel()
        generationTask = Task {
            thinking = true
            try? await Task.sleep(for: .milliseconds(400))
            let turn = eng.resolveProbe(value: value, step: step)
            if Task.isCancelled { thinking = false; return }
            thinking = false
            deliver(turn, step: step, userSpoke: true)
        }
    }

    /// Engine-independent safety hand-off (0020): if the user's free text reads as
    /// crisis language, step out of the reflective role and point to real help
    /// instead of prompting further. Returns true when it handled the turn.
    private func handleDistress(_ text: String?) -> Bool {
        guard let text, SafetyNet.isDistress(text) else { return false }
        generationTask?.cancel()
        thinking = false
        appendAssistant(SafetyNet.response)
        lastSuggestedReplies = []
        canDeepen = false
        return true
    }

    /// A reply during the back-and-forth (a suggested-reply tap, typed, or spoken).
    private func continueConversation(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        // If they'd rather type than tap a probe, dismiss it and just continue.
        if activeProbe != nil { activeProbe = nil; probeQueue = [] }
        let msg = ChatMessage(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                              text: t, isSensitive: target.isSensitive)
        append(msg)
        journalIfLong(t, for: msg)
        convoHistory.append("Me: \(t)")
        if handleDistress(t) { return }
        runTurn(userText: t)
    }

    private func goDeeper() { runTurn(userText: nil) }

    /// Ask the engine for the next turn. Always cancellable — Open never waits on it.
    /// The tree engine is instant; the brief delay is just a beat of "typing".
    private func runTurn(userText: String?) {
        guard let eng = engine else { return }
        eng.guardContext = currentGuardContext()   // 0027 — night/low-energy branches
        let key = pendingCanonicalKey ?? "other"
        let step = convoStep
        let hist = convoHistory
        let tgt = target
        generationTask?.cancel()
        generationTask = Task {
            thinking = true
            try? await Task.sleep(for: .milliseconds(450))   // a beat of "typing"
            let turn = await eng.turn(userText: userText, canonicalKey: key, step: step,
                                      target: tgt, history: hist)
            if Task.isCancelled { thinking = false; return }
            thinking = false
            deliver(turn, step: step, userSpoke: userText != nil)
        }
    }

    /// Render the engine's turn: a plain text turn (bubble + chips), an interactive
    /// **probe module** (an inline card, 0025), or — when exhausted — a graceful close.
    private func deliver(_ turn: DirectorTurn?, step: Int, userSpoke: Bool) {
        guard let turn else {
            canDeepen = false
            lastSuggestedReplies = []
            if userSpoke {     // tree exhausted but the user engaged — close gracefully
                if phase == .conversing { phase = .closing }
                appendAssistant("Thanks for naming that. Whenever you're ready, open \(target.displayName) — or just lock your phone and you're done.")
                checkpoint()   // 0026 — the close is a yield too; Back returns to the last question
                promptFeeling()
            }
            return
        }
        // 0029 — a harness-arm module node: offer the pull-out inline (if the feature is
        // on), else treat it as a gentle close. Finishes the old "A timer" dead ends.
        if turn.module == HarnessScheduler.armModuleId {
            appendAssistant(turn.message, actionKey: engine?.location)
            lastSuggestedReplies = []
            canDeepen = false
            convoStep = step + 1
            convoHistory.append("AM: \(turn.message)")
            if HarnessSettings.shared.enabled {
                harnessArmActive = true
            } else if userSpoke {
                appendAssistant("Whenever you're ready, open \(target.displayName) — or just put it down.")
            }
            checkpoint()
            return
        }
        if let pid = turn.module, let probe = ProbeCatalog.probe(pid) {   // a probe node
            appendAssistant(turn.message, actionKey: "probe:\(pid)")
            lastSuggestedReplies = []
            canDeepen = false
            convoStep = step + 1
            convoHistory.append("AM: \(turn.message)")
            activeProbeIsTreeNode = true
            activeProbe = probe
            checkpoint()   // 0026 — a tree-node probe card is a rewindable yield
            return
        }
        // Stamp treeId:nodeId so the transcript is replayable per node (0024).
        appendAssistant(turn.message, actionKey: engine?.location)
        lastSuggestedReplies = turn.suggestedReplies
        canDeepen = turn.canDeepen
        convoStep = step + 1
        convoHistory.append("AM: \(turn.message)")
        checkpoint()   // 0026 — a text turn's chips are a rewindable yield
    }

    private func journalIfLong(_ text: String, for message: ChatMessage) {
        guard !isDemo, text.count >= 80 else { return }   // 0012 optional depth
        let entry = JournalEntry(kind: "text", transcript: text, isSensitive: target.isSensitive)
        ctx.insert(entry); ctx.saveRecordingFailure()
        journalEntryByMessage[message.id] = entry   // 0026 — so a rewind can delete it too
    }

    // MARK: Rewind (0026) — step back through the chat like a form

    /// Snapshot the current user-yield so `rewind()` can return to it. Called right
    /// after presenting a question (chips), a probe card, the opening reason prompt,
    /// or the graceful close — never on a distress turn (those never reach `deliver`).
    private func checkpoint() {
        guard !isDemo, let boundary = messages.last?.id else { return }
        checkpoints.append(Checkpoint(
            boundaryMessageId: boundary,
            enginePath: engine?.path ?? [],
            hadEngine: engine != nil,
            convoStep: convoStep,
            convoHistory: convoHistory,
            lastSuggestedReplies: lastSuggestedReplies,
            canDeepen: canDeepen,
            phase: phase,
            pendingReasonLabel: pendingReasonLabel,
            pendingCanonicalKey: pendingCanonicalKey,
            activeProbeId: activeProbe?.id,
            activeProbeIsTreeNode: activeProbeIsTreeNode,
            probeQueueIds: probeQueue.map(\.id),
            feeling: feeling,
            feelingAsked: feelingAsked,
            signalCount: sessionSignals.count,
            probesShownCount: probesShown.count))
    }

    /// **Back** — drop the current yield and restore the previous one: truncate the
    /// message tail (deleting the rows, their probe `StateSignal`s, and any
    /// `JournalEntry` / audio they created — hard-delete, B1), rewind the engine, and
    /// re-present the previous question **including re-popping its custom card**. The
    /// engine is deterministic, so re-answering simply re-flows the branch.
    private func rewind() {
        guard canRewind else { return }
        generationTask?.cancel()
        thinking = false
        breatherActive = false
        feelingPromptActive = false

        checkpoints.removeLast()                       // drop the current question…
        let prev = checkpoints[checkpoints.count - 1]  // …land on the previous one

        // 1. Delete the message tail (persisted rows + the in-memory array), cleaning
        //    up any JournalEntry / audio file a rewound long-text or voice turn made.
        if let cut = messages.firstIndex(where: { $0.id == prev.boundaryMessageId }) {
            for stale in messages[(cut + 1)...] {
                if let entry = journalEntryByMessage.removeValue(forKey: stale.id) {
                    JournalStore.deleteFile(for: entry)
                    ctx.delete(entry)
                }
                ctx.delete(stale)
            }
            messages.removeSubrange((cut + 1)...)
        }
        // 2. Unwind probe signals by COUNT (one answer can emit several — e.g. the
        //    mood meter logs both valence and energy).
        if sessionSignals.count > prev.signalCount {
            for sig in sessionSignals[prev.signalCount...] { ctx.delete(sig) }
            sessionSignals.removeLast(sessionSignals.count - prev.signalCount)
        }
        probesShown = Array(probesShown.prefix(prev.probesShownCount))
        ctx.saveRecordingFailure()

        // 3. Restore the engine + scalar state.
        if prev.hadEngine { engine?.restore(path: prev.enginePath) } else { engine = nil }
        convoStep = prev.convoStep
        convoHistory = prev.convoHistory
        lastSuggestedReplies = prev.lastSuggestedReplies
        canDeepen = prev.canDeepen
        phase = prev.phase
        pendingReasonLabel = prev.pendingReasonLabel
        pendingCanonicalKey = prev.pendingCanonicalKey
        probeQueue = prev.probeQueueIds.compactMap(ProbeCatalog.probe)
        feeling = prev.feeling
        feelingAsked = prev.feelingAsked

        // 4. Re-present the input surface — chips OR the custom card re-pops inline.
        //    (The transcript re-pins to the bottom via the existing message-count /
        //    activeProbe onChange handlers, which honor Reduce Motion.)
        if let pid = prev.activeProbeId {
            activeProbeIsTreeNode = prev.activeProbeIsTreeNode
            activeProbe = ProbeCatalog.probe(pid)
        } else {
            activeProbe = nil
        }
    }

    /// **Phase 2 (0026)** — rewind straight to the checkpoint a tapped user answer
    /// belongs to (the question it answered), by single-stepping until we reach it.
    private func rewind(toAnswer message: ChatMessage) {
        guard canRewind,
              let mi = messages.firstIndex(where: { $0.id == message.id }),
              // the target is the newest checkpoint whose boundary precedes this answer
              let target = checkpoints.last(where: { cp in
                  (messages.firstIndex(where: { $0.id == cp.boundaryMessageId }) ?? Int.max) < mi
              })
        else { return }
        var guardrail = 0
        while checkpoints.count > 1, checkpoints.last?.id != target.id, guardrail < 64 {
            rewind()
            guardrail += 1
        }
    }

    // MARK: Breather (inline 60s)

    private func showBreather() {
        fieldFocused = false
        breatherUsed = true        // it's contextual at the close — don't re-offer it
        breatherActive = true
    }

    private func breatherEnded() {
        breatherActive = false
        appendAssistant("How's that land? You can open \(target.displayName) or put it down.")
    }

    // MARK: Harness (0029) — arm a pull-out inline from a harness.arm node

    private func harnessArmDismissed() {
        harnessArmActive = false
        appendAssistant("No timer, then. Whenever you're ready, open \(target.displayName) — or put it down.")
    }

    private func harnessArmed(_ minutes: Int) {
        commitTick &+= 1               // 0030 — "locked in": the same success pattern as put-it-down
        showHarnessArmSheet = false
        harnessArmActive = false
        if !isDemo { HarnessScheduler.arm(target: target, minutes: minutes) }
        appendAssistant("Harness set — I'll nudge you to come up for air in about \(minutes) minutes. Enjoy \(target.displayName).")
    }

    // MARK: Feeling — the optional mood tap at close (0024)

    /// Offer the one-tap feeling marker once per session, at a natural close.
    private func promptFeeling() {
        guard !isDemo, !feelingAsked, feeling == nil else { return }
        feelingAsked = true
        feelingPromptActive = true
    }

    private func pickFeeling(_ emoji: String) {
        pickTick &+= 1                 // 0030 — the closing feeling is a pick, like a probe wedge
        feeling = emoji
        feelingPromptActive = false
        if let a = loggedAttempt { a.feeling = emoji }
        logEmojiFeeling(emoji)     // 0025 — the close feeling is also a mood signal in the corpus
        ctx.saveRecordingFailure()
        appendAssistant("Noted — \(emoji). Thanks for marking it.")
    }

    /// The close feeling tap, generalized to a `ProbeKind.emoji` mood signal (0025).
    private func logEmojiFeeling(_ emoji: String) {
        guard !isDemo else { return }
        let count = max(CheckInCatalog.moodEmojis.count - 1, 1)
        let v = Double(CheckInCatalog.moodEmojis.firstIndex(of: emoji) ?? 0) / Double(count)
        let sig = StateSignal(attemptId: loggedAttempt?.id, key: "mood", value: v, text: emoji,
                              kind: ProbeKind.emoji.rawValue, packId: "mood")
        ctx.insert(sig); sessionSignals.append(sig)
    }

    private func skipFeeling() { feelingPromptActive = false }

    // MARK: Voice — press-and-hold

    private func startHold() {
        guard !recorder.isRecording else { return }
        Task {
            guard await recorder.requestPermission() else {
                recordStatus = "Microphone access is needed to record."
                return
            }
            recordStatus = ""
            do { recordingRel = try recorder.start() }
            catch { recordStatus = "Couldn't start recording." }
        }
    }

    private func endHold() {
        guard recorder.isRecording else { return }
        let duration = recorder.stop()
        guard let rel = recordingRel else { return }
        recordingRel = nil
        Task {
            let text = (await Transcriber.transcribe(JournalRecorder.url(forRelPath: rel)) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            sendVoice(rel: rel, duration: duration, transcript: text)
        }
    }

    private func sendVoice(rel: String, duration: Double, transcript: String) {
        recordStatus = ""
        let display = transcript.isEmpty ? "🎙️ Voice note" : transcript
        let msg = ChatMessage(targetId: target.id, role: ChatRole.user, kind: ChatKind.voice,
                              text: display, audioRelPath: rel,
                              transcriptStatus: transcript.isEmpty ? "deferred" : "done",
                              isSensitive: target.isSensitive)
        append(msg)
        if !isDemo {
            let entry = JournalEntry(kind: "audio", fileRelPath: rel,
                                     transcript: transcript.isEmpty ? nil : transcript,
                                     durationSec: duration, isSensitive: target.isSensitive)
            entry.transcriptStatus = transcript.isEmpty ? "deferred" : "done"
            ctx.insert(entry); ctx.saveRecordingFailure()
            journalEntryByMessage[msg.id] = entry   // 0026 — a rewind deletes the entry + audio
        }
        if phase == .awaitingReason {
            answer(reasonText: transcript.isEmpty ? nil : transcript)
        } else if phase == .awaitingScheme {
            // Spoken scheme attempt ("instagram" normalizes to instagram://) — never
            // route this into the dialogue engine.
            if !transcript.isEmpty { attemptScheme(transcript) }
        } else if !transcript.isEmpty {
            convoHistory.append("Me: \(transcript)")
            if handleDistress(transcript) { return }
            runTurn(userText: transcript)
        }
    }

    // MARK: Outcomes

    /// Open — a confirmed open. Cancels any in-flight generation so the model never
    /// delays the user; deep-links back (0016) + stamps the cooldown (0013).
    ///
    /// Without a URL scheme we can't launch the app — dismissing silently here read
    /// as "it's broken", so instead we explain and offer to take a pasted scheme.
    private func proceed() {
        generationTask?.cancel()
        stopRecordingIfNeeded()
        resolve(outcome: Outcome.opened)
        if !isDemo {
            RetriggerGuard.stamp(target.id)
            if target.canDeepLink, let url = URL(string: target.urlScheme) {
                DeepLinkEcho.stamp(target.id)   // the re-fire we cause is this same reach (0035)
                openURL(url) { _ in finish() }
                return
            }
            #if os(macOS)
            // Mac interception is reactive (0034): the app is already open and
            // frontmost *behind* the panel. Proceeding is just getting out of
            // the way — no deep link, no scheme to collect.
            finish()
            return
            #endif
            appendAssistant("\(target.displayName) is a custom app you added, and I can't open it for you because it doesn't have a URL scheme. If you know it, paste it here (like instagram://) and I'll open the app and save it for next time. Searching the web for \"\(target.displayName) URL scheme\" usually finds it. Or just open it from your Home Screen now.")
            breatherActive = false   // a running breather's follow-up doesn't fit this phase
            activeProbe = nil        // nor a half-answered probe card
            phase = .awaitingScheme
            lastSuggestedReplies = []
            return
        }
        finish()
    }

    /// Snooze (0035): arm the pause, then continue on to the app they were reaching
    /// for via the normal open path — `proceed()` resolves the attempt as a confirmed
    /// open, stamps the re-trigger + echo guards (so the deep-link re-fire is neither
    /// shown nor double-counted), and either deep-links out (iOS) or just dismisses
    /// the panel (macOS, where the app is already frontmost behind it).
    private func snooze(_ preset: PausePreset) {
        let until = preset.endDate()
        PauseState.shared.pause(until: until)   // arms + updates the home banner's observers
        #if os(iOS)
        // iOS scheme-less custom app: it can't be deep-linked, and `proceed()`'s
        // pasted-scheme prompt is the opposite of "leave me alone" — so confirm the
        // snooze took effect and rest instead. (On macOS every target is scheme-less
        // but reactive, so this branch is compiled out and proceed() handles it.)
        if !target.canDeepLink {
            generationTask?.cancel()
            stopRecordingIfNeeded()
            resolve(outcome: Outcome.opened)
            RetriggerGuard.stamp(target.id)
            appendAssistant("Paused \(PausePhrase.describe(until)). Open \(target.displayName) from your Home Screen whenever you're ready.")
            breatherActive = false
            activeProbe = nil
            phase = .resting
            lastSuggestedReplies = []
            return
        }
        #endif
        proceed()
    }

    /// The user pasted a URL scheme for a custom app: echo it, then try it.
    private func submitScheme(_ text: String) {
        append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                     text: text, isSensitive: target.isSensitive))
        attemptScheme(text)
    }

    /// Try a candidate scheme, and only persist it if it actually launches something.
    /// (Also the voice path's entry — the voice bubble is already appended there.)
    private func attemptScheme(_ text: String) {
        let scheme = SchemeRegistry.normalize(text)
        guard !scheme.isEmpty, let url = URL(string: scheme) else {
            appendAssistant("That doesn't look like a URL scheme. It's usually short, like instagram:// or fb://. Try again, or open \(target.displayName) yourself.")
            return
        }
        // Armed BEFORE the launch, not inside the completion: the automation can fire
        // before `openURL` calls back, and an un-armed echo there would double-count
        // the reach. If the scheme turns out to launch nothing, we un-arm below —
        // otherwise a stale window would swallow a genuine open of that app moments
        // later (0035).
        DeepLinkEcho.stamp(target.id)
        openURL(url) { accepted in
            if accepted {
                target.urlScheme = scheme
                ctx.saveRecordingFailure()
                finish()
            } else {
                DeepLinkEcho.clear(target.id)   // nothing launched, so nothing to echo
                appendAssistant("That didn't launch anything, so I didn't save it. Double-check the scheme and try again, or open \(target.displayName) yourself.")
            }
        }
    }

    /// Put it down — a deliberate non-open, the celebrated option (0020). Logs an
    /// attempt, affirms the choice, and rests (Open stays available if they change
    /// their mind; the ✕ or locking the phone ends it).
    private func leave() {
        generationTask?.cancel()
        stopRecordingIfNeeded()
        breatherActive = false
        resolve(outcome: Outcome.attempted)
        #if os(macOS)
        // The Mac can't quit the app for you (sandbox), and it opened before we
        // could ask (reactive interception, 0034) — own that honestly, and move
        // the user's focus to the mirror instead of the feed behind the panel.
        appendAssistant("That's a real win — \(target.displayName) is still open behind this window, but you don't have to go back to it. I'll bring your mirror forward; close \(target.displayName) whenever you like. (Tap ✕ to finish here.)")
        MacFocus.showMirror()
        #else
        appendAssistant("That's a real win — choosing not to open it is the whole point. Lock your phone or swipe up whenever; nothing else to do here. (Or tap ✕ to close.)")
        #endif
        phase = .resting
        lastSuggestedReplies = []
        promptFeeling()
    }

    /// Close (the ✕) — backed out without confirming an open. If they already
    /// confirmed an open (e.g. a scheme-less app waiting on a pasted scheme), keep
    /// that outcome rather than downgrading it to "attempted".
    private func closeChat() {
        generationTask?.cancel()
        stopRecordingIfNeeded()
        if loggedAttempt?.outcome != Outcome.opened {
            resolve(outcome: Outcome.attempted)
        }
        finish()
    }

    private func stopRecordingIfNeeded() {
        if recorder.isRecording { _ = recorder.stop() }
        recordingRel = nil
    }

    /// Upsert the single `Attempt` for this reach (eagerly created when the reflection
    /// showed), so "put it down" then "open anyway" updates one row rather than
    /// logging twice. Every resolution refreshes the full row — outcome, the reason
    /// (named after creation), the real decision time, and the analysis substrate
    /// (tree, path, feeling, probes) that only exists once the dialogue has run.
    private func resolve(outcome: String) {
        guard !isDemo else { return }
        let a: Attempt
        if let existing = loggedAttempt {
            a = existing
        } else {
            a = Attempt(
                target: target, reasonId: nil,
                reasonLabel: pendingReasonLabel, canonicalKey: pendingCanonicalKey,
                outcome: outcome, startedAt: startedAt,
                secondsToDecide: Date().timeIntervalSince(startedAt), surface: surface)
            ctx.insert(a)
            loggedAttempt = a
        }
        a.outcome = outcome
        a.reasonLabel = pendingReasonLabel
        a.canonicalKey = pendingCanonicalKey
        a.secondsToDecide = Date().timeIntervalSince(startedAt)
        // 0024 — the analysis substrate: which tree ran, the path through it, the feeling.
        a.treeId = engine?.treeId
        a.nodePath = engine?.nodePathString
        if a.feeling == nil { a.feeling = feeling }
        // 0025 — which probe modules were woven in this session.
        a.probesShown = probesShown.isEmpty ? nil : probesShown.joined(separator: ",")
        // Link any signals captured before the Attempt existed (probes run mid-session).
        for s in sessionSignals where s.attemptId == nil { s.attemptId = a.id }
        ctx.saveRecordingFailure()
        // 0052 — a bare count of completed reflections. Deliberately NOT the
        // outcome, the app, or the reason: those live in the research stream,
        // behind its own explicit consent, in aggregate.
        UsageAnalytics.shared.send(.reflectionCompleted)
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        onFinish()
    }
}
