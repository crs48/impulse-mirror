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
    // to take a pasted scheme, save it, and launch the app with it (0024).
    private enum Phase { case awaitingReason, conversing, resting, awaitingScheme }

    @State private var messages: [ChatMessage] = []
    @State private var suggestions: [ReasonSuggestion] = []   // per-app ranked chips (0019)
    @State private var phase: Phase = .awaitingReason
    @State private var thinking = false

    // The introspection engine + its running state (0020).
    @State private var engine: (any ChatEngine)?
    @State private var convoStep = 0
    @State private var convoHistory: [String] = []
    @State private var lastSuggestedReplies: [String] = []
    @State private var canDeepen = true
    @State private var generationTask: Task<Void, Never>?
    @State private var breatherActive = false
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

    // MARK: Chips (the menu of agency, every turn)

    private var openChip: ReplyChip {
        ReplyChip(label: "Open \(target.displayName)", action: .proceed, symbol: "arrow.right")
    }
    private var breatherChip: ReplyChip {
        ReplyChip(label: "60-second breather", action: .breather, symbol: "wind")
    }
    private var leaveChip: ReplyChip {
        ReplyChip(label: "Put it down", action: .leave, symbol: "hand.wave")
    }

    private var chips: [ReplyChip] {
        switch phase {
        case .awaitingReason:
            var c = reasonChips()
            c.append(openChip)
            c.append(breatherChip)
            c.append(leaveChip)
            return c
        case .conversing:
            var c = lastSuggestedReplies.map { ReplyChip(label: $0, action: .reply($0)) }
            c.append(openChip)
            if canDeepen { c.append(ReplyChip(label: "Go deeper", action: .introspect, symbol: "text.bubble")) }
            c.append(breatherChip)
            c.append(leaveChip)
            return c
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
        engine = ChatDirector.engine(isDemo: isDemo)
        if !isDemo { loadHistory() }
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
        try? ctx.save()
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

    private func append(_ message: ChatMessage) {
        messages.append(message)
        guard !isDemo else { return }     // demo never persists
        ctx.insert(message)
        try? ctx.save()
    }

    private func appendAssistant(_ text: String) {
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                     text: text, isSensitive: target.isSensitive))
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
            append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                         text: text, isSensitive: target.isSensitive))
            journalIfLong(text)
            answer(reasonText: text)
        } else if phase == .awaitingScheme {
            submitScheme(text)
        } else {
            continueConversation(text)
        }
    }

    /// The user pasted a URL scheme for a custom app (0024): echo it, then try it.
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
        openURL(url) { accepted in
            if accepted {
                target.urlScheme = scheme
                try? ctx.save()
                finish()
            } else {
                appendAssistant("That didn't launch anything, so I didn't save it. Double-check the scheme and try again, or open \(target.displayName) yourself.")
            }
        }
    }

    /// First reason named → record it for the eventual `Attempt`, then open the
    /// engine-driven back-and-forth.
    private func answer(reasonText: String? = nil, label: String? = nil, canonicalKey: String? = nil) {
        pendingReasonLabel = label ?? reasonText
        pendingCanonicalKey = canonicalKey ?? reasonText.map { CanonicalTagger.tag($0) }
        let reason = (reasonText ?? label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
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
    private func runTurn(userText: String?) {
        let eng = engine ?? ScriptedEngine()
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
                if userText != nil {     // engine exhausted but the user spoke — close gracefully
                    appendAssistant("Thanks for naming that. Whenever you're ready — open \(tgt.displayName), take a breather, or put it down.")
                }
                return
            }
            appendAssistant(turn.message)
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
        breatherActive = true
    }

    private func breatherEnded() {
        breatherActive = false
        let followUp = phase == .awaitingReason
            ? "Nice. You can tell me what's pulling you, open \(target.displayName), or put it down."
            : "How's that land? We can keep talking, you can open \(target.displayName), or put it down."
        appendAssistant(followUp)
    }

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
        } else if phase == .awaitingScheme {
            // Spoken scheme attempt ("instagram" normalizes to instagram://) — never
            // route this into the introspection engine.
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
    /// as "it's broken", so instead we say so and rest: the cooldown is stamped, the
    /// user re-taps the app's icon and sails through.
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
            appendAssistant("\(target.displayName) is a custom app you added, and I can't open it for you because it doesn't have a URL scheme. If you know it, paste it here (like instagram://) and I'll open the app and save it for next time. Searching the web for \"\(target.displayName) URL scheme\" usually finds it. Or just open it from your Home Screen now.")
            breatherActive = false   // a running breather's follow-up doesn't fit this phase
            phase = .awaitingScheme
            lastSuggestedReplies = []
            return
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
    /// logging twice. Fills in the outcome, the reason (named after creation), and the
    /// real decision time.
    private func resolve(outcome: String) {
        guard !isDemo else { return }
        if let a = loggedAttempt {
            a.outcome = outcome
            a.reasonLabel = pendingReasonLabel
            a.canonicalKey = pendingCanonicalKey
            a.secondsToDecide = Date().timeIntervalSince(startedAt)
        } else {
            let a = Attempt(
                target: target, reasonId: nil,
                reasonLabel: pendingReasonLabel, canonicalKey: pendingCanonicalKey,
                outcome: outcome, startedAt: startedAt,
                secondsToDecide: Date().timeIntervalSince(startedAt), surface: surface)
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
