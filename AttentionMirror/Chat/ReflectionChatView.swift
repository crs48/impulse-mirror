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

    private enum Phase { case awaitingReason, conversing, closing, resting }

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
    @State private var feeling: String?                 // optional mood marked at close (0024)
    @State private var feelingPromptActive = false
    @State private var feelingAsked = false
    @State private var viewportHeight: CGFloat = 0    // transcript viewport; bottom-aligns short threads (0023)

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var recordStatus = ""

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
        .background(Color(.systemBackground))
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
        .task { await startConversation() }
    }

    // MARK: Layout

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: target.sfSymbol)
            Text(target.displayName)
                .font(.system(.headline, design: .rounded).weight(.semibold))
            Spacer()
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
                        MessageBubble(message: msg).id(msg.id)
                    }
                    if thinking { TypingIndicator().id("thinking") }
                    if breatherActive { BreatherCard(onEnd: breatherEnded).id("breather") }
                    if feelingPromptActive { FeelingRow(onPick: pickFeeling, onSkip: skipFeeling).id("feeling") }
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
            .onChange(of: feelingPromptActive) { _, _ in scrollToEnd(proxy) }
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

    /// Open is the only ever-present action (rendered as the pinned button, bottom
    /// right). Every *prompt* is contextual: reason chips while naming a reason, the
    /// current dialogue node's own choices while talking, and a breather / "put it
    /// down" offer only at the natural close — never a fixed menu on every turn.
    private var openChip: ReplyChip {
        ReplyChip(label: "Open \(target.displayName)", action: .proceed, symbol: "arrow.right")
    }

    private var chips: [ReplyChip] {
        switch phase {
        case .awaitingReason:
            return reasonChips() + [openChip]
        case .conversing:
            var c = lastSuggestedReplies.map { ReplyChip(label: $0, action: .reply($0)) }
            if canDeepen { c.append(ReplyChip(label: "Go deeper", action: .introspect, symbol: "text.bubble")) }
            c.append(openChip)
            return c
        case .closing:
            // The reflection has wound down — *here* a breather and "put it down"
            // make sense (the closing line invites them); offered once, then gone.
            var c: [ReplyChip] = []
            if !breatherUsed {
                c.append(ReplyChip(label: "60-second breather", action: .breather, symbol: "wind"))
            }
            c.append(ReplyChip(label: "Put it down", action: .leave, symbol: "hand.wave"))
            c.append(openChip)
            return c
        case .resting:
            return [ReplyChip(label: "Open \(target.displayName) anyway", action: .proceed,
                              symbol: "arrow.right")]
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
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.statsCard,
                     text: ChatDirector.openingHeadline(target: target, stats: stats),
                     isSensitive: target.isSensitive))
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                     text: ChatDirector.openingQuestion(target: target),
                     isSensitive: target.isSensitive))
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
    /// lens than last time).
    private func loadRecentAttempts() {
        let id = target.id
        var descriptor = FetchDescriptor<Attempt>(
            predicate: #Predicate { $0.target?.id == id },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 5
        recentAttempts = (try? ctx.fetch(descriptor)) ?? []
    }

    private func append(_ message: ChatMessage) {
        messages.append(message)
        guard !isDemo else { return }     // demo never persists
        ctx.insert(message)
        try? ctx.save()
    }

    private func appendAssistant(_ text: String, actionKey: String? = nil) {
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                     text: text, actionKey: actionKey, isSensitive: target.isSensitive))
    }

    // MARK: Input — reason (first turn) vs. conversational reply (after)

    private func handleChip(_ action: ChatAction) {
        switch action {
        case .reason(let label, let key): chooseReason(label: label, canonicalKey: key)
        case .reply(let text):            continueConversation(text)
        case .proceed:                    proceed()
        case .breather:                   showBreather()
        case .introspect:                 goDeeper()
        case .leave:                      leave()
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
            append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                         text: text, isSensitive: target.isSensitive))
            journalIfLong(text)
            answer(reasonText: text)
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
        engine = DialogueTreeEngine(tree: tree, seed: sessionSeed)
        convoStep = 0
        convoHistory = reason.isEmpty ? [] : ["Me: \(reason)"]
        phase = .conversing
        if handleDistress(reasonText) { return }
        runTurn(userText: reason.isEmpty ? nil : reason)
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
        append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                     text: t, isSensitive: target.isSensitive))
        journalIfLong(t)
        convoHistory.append("Me: \(t)")
        if handleDistress(t) { return }
        runTurn(userText: t)
    }

    private func goDeeper() { runTurn(userText: nil) }

    /// Ask the engine for the next turn. Always cancellable — Open never waits on it.
    /// The tree engine is instant; the brief delay is just a beat of "typing".
    private func runTurn(userText: String?) {
        guard let eng = engine else { return }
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
            guard let turn else {
                canDeepen = false
                lastSuggestedReplies = []
                if userText != nil {     // tree exhausted but the user spoke — close gracefully
                    if phase == .conversing { phase = .closing }   // now a breather / put-it-down makes sense
                    appendAssistant("Thanks for naming that. Whenever you're ready — open \(tgt.displayName), take a breather, or put it down.")
                    promptFeeling()
                }
                return
            }
            // Stamp treeId:nodeId so the transcript is replayable per node (0024).
            appendAssistant(turn.message, actionKey: eng.location)
            lastSuggestedReplies = turn.suggestedReplies
            canDeepen = turn.canDeepen
            convoStep = step + 1
            convoHistory.append("AM: \(turn.message)")
        }
    }

    private func journalIfLong(_ text: String) {
        guard !isDemo, text.count >= 80 else { return }   // 0012 optional depth
        let entry = JournalEntry(kind: "text", transcript: text, isSensitive: target.isSensitive)
        ctx.insert(entry); try? ctx.save()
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

    // MARK: Feeling — the optional mood tap at close (0024)

    /// Offer the one-tap feeling marker once per session, at a natural close.
    private func promptFeeling() {
        guard !isDemo, !feelingAsked, feeling == nil else { return }
        feelingAsked = true
        feelingPromptActive = true
    }

    private func pickFeeling(_ emoji: String) {
        feeling = emoji
        feelingPromptActive = false
        if let a = loggedAttempt { a.feeling = emoji; try? ctx.save() }   // backfill if already logged
        appendAssistant("Noted — \(emoji). Thanks for marking it.")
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
        append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.voice,
                     text: display, audioRelPath: rel,
                     transcriptStatus: transcript.isEmpty ? "deferred" : "done",
                     isSensitive: target.isSensitive))
        if !isDemo {
            let entry = JournalEntry(kind: "audio", fileRelPath: rel,
                                     transcript: transcript.isEmpty ? nil : transcript,
                                     durationSec: duration, isSensitive: target.isSensitive)
            entry.transcriptStatus = transcript.isEmpty ? "deferred" : "done"
            ctx.insert(entry); try? ctx.save()
        }
        if phase == .awaitingReason {
            answer(reasonText: transcript.isEmpty ? nil : transcript)
        } else if !transcript.isEmpty {
            convoHistory.append("Me: \(transcript)")
            if handleDistress(transcript) { return }
            runTurn(userText: transcript)
        }
    }

    // MARK: Outcomes

    /// Open — a confirmed open. Cancels any in-flight generation so the model never
    /// delays the user; deep-links back (0016) + stamps the cooldown (0013).
    private func proceed() {
        generationTask?.cancel()
        stopRecordingIfNeeded()
        resolve(outcome: Outcome.opened)
        if !isDemo {
            ReflectCooldown.stamp(target.id)
            if target.canDeepLink, let url = URL(string: target.urlScheme) {
                openURL(url) { _ in finish() }
                return
            }
        }
        finish()
    }

    /// Put it down — a deliberate non-open, the celebrated option (0020). Logs an
    /// attempt, affirms the choice, and rests (Open stays available if they change
    /// their mind; the ✕ or locking the phone ends it).
    private func leave() {
        generationTask?.cancel()
        stopRecordingIfNeeded()
        breatherActive = false
        resolve(outcome: Outcome.attempted)
        appendAssistant("That's a real win — choosing not to open it is the whole point. Lock your phone or swipe up whenever; nothing else to do here. (Or tap ✕ to close.)")
        phase = .resting
        lastSuggestedReplies = []
        promptFeeling()
    }

    /// Close (the ✕) — backed out without confirming an open.
    private func closeChat() {
        generationTask?.cancel()
        stopRecordingIfNeeded()
        resolve(outcome: Outcome.attempted)
        finish()
    }

    private func stopRecordingIfNeeded() {
        if recorder.isRecording { _ = recorder.stop() }
        recordingRel = nil
    }

    /// Upsert the single `Attempt` for this reach, so "put it down" then "open anyway"
    /// updates one row rather than logging twice.
    private func resolve(outcome: String) {
        guard !isDemo else { return }
        if let a = loggedAttempt {
            a.outcome = outcome
            if a.feeling == nil { a.feeling = feeling }
        } else {
            let a = Attempt(
                target: target, reasonId: nil,
                reasonLabel: pendingReasonLabel, canonicalKey: pendingCanonicalKey,
                outcome: outcome, startedAt: startedAt,
                secondsToDecide: Date().timeIntervalSince(startedAt), surface: surface)
            // 0024 — the analysis substrate: which tree ran, the path through it, the feeling.
            a.treeId = engine?.treeId
            a.nodePath = engine?.nodePathString
            a.feeling = feeling
            ctx.insert(a)
            loggedAttempt = a
        }
        try? ctx.save()
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        onFinish()
    }
}
