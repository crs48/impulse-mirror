import SwiftUI
import SwiftData

/// The conversational reflection surface (0018) — the chat replacement for
/// `ReflectionView`. You answer "why are you reaching for <app>?" by tapping a
/// reason chip, typing a diary line, or **holding the mic** to speak; the
/// assistant replies in-thread with your trend and offers next steps (continue,
/// pause, introspect more). Everything stays in the thread.
///
/// It is a presentation + capture layer: the data of record is still the `Attempt`
/// (logged at the terminal action, exactly like `ReflectionView`) and the
/// `JournalEntry` (for voice / long-text). The per-app `ChatMessage` thread is the
/// diary you can scroll back through.
struct ReflectionChatView: View {
    let target: Target
    let startedAt: Date
    var surface: String = "appIntent"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]

    private enum Phase { case awaitingReason, deciding }

    @State private var messages: [ChatMessage] = []
    @State private var suggestions: [ReasonSuggestion] = []   // per-app ranked chips (0019)
    @State private var phase: Phase = .awaitingReason
    @State private var thinking = false

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var recordStatus = ""

    @State private var pendingReasonLabel: String?
    @State private var pendingCanonicalKey: String?
    @State private var introspectRound = 0
    @State private var showingSitWith = false
    @State private var resolved = false   // guards against double-logging the same reach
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
        .safeAreaInset(edge: .bottom) {
            ChatComposer(
                chips: chips,
                draft: $draft,
                isRecording: recorder.isRecording,
                recordHint: recordStatus.isEmpty ? "Recording… release to send" : recordStatus,
                fieldFocused: $fieldFocused,
                onChip: handleChip,
                onSend: send,
                onHoldStart: startHold,
                onHoldEnd: endHold
            )
        }
        .fullScreenCover(isPresented: $showingSitWith) {
            // Ending the pause returns to the thread underneath — it does not close
            // the reflection.
            SitWithFlow(onLeave: { showingSitWith = false })
        }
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
                Image(systemName: "chevron.down")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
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
                LazyVStack(spacing: 8) {
                    ForEach(messages, id: \.id) { MessageBubble(message: $0).id($0.id) }
                    if thinking { TypingIndicator().id("thinking") }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in scrollToEnd(proxy) }
            .onChange(of: thinking) { _, _ in scrollToEnd(proxy) }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(.snappy) {
            if thinking { proxy.scrollTo("thinking", anchor: .bottom) }
            else if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
        }
    }

    // MARK: Chips (depend on phase)

    private var chips: [ReplyChip] {
        switch phase {
        case .awaitingReason:
            // The reason fast path (capped per 0003) plus an always-present
            // keyboard-free exit — Continue is one tap even before you reflect.
            // When personalization is on (0019), the reasons are ranked per-app
            // from your own history, optionally with an inline "this week" count.
            let personalize = Personalization.shared
            var c: [ReplyChip]
            if !isDemo && personalize.rankSuggestions {
                // While the ranking loads, show no reason chips (rather than the
                // static order, which would then visibly reorder) — they appear
                // alongside the assistant's greeting a moment later.
                c = suggestions.map { s in
                    ReplyChip(label: s.label,
                              action: .reason(label: s.label, canonicalKey: s.canonicalKey),
                              detail: (personalize.showCounts && s.weekCount > 0) ? "· \(s.weekCount) this wk" : nil)
                }
            } else {
                c = reasons.prefix(6).map { r in
                    ReplyChip(label: r.label, action: .reason(label: r.label, canonicalKey: r.canonicalKey))
                }
            }
            c.append(ReplyChip(label: "Continue to \(target.displayName)", action: .proceed,
                               symbol: "arrow.right", prominent: true))
            return c
        case .deciding:
            let canIntrospect = ChatDirector.followUp(
                canonicalKey: pendingCanonicalKey ?? "other", round: introspectRound) != nil
            return ChatDirector.decisionChips(target: target, canIntrospect: canIntrospect)
        }
    }

    // MARK: Conversation lifecycle

    private func startConversation() async {
        guard !started else { return }
        started = true
        if !isDemo { loadHistory() }
        let stats = await ChatDirector.todayStats(targetId: target.id, container: AppDatabase.shared.container)
        // Rank the reason chips per-app from history (0019). Computed once per
        // conversation and held for the session — within-session stability avoids
        // the mid-session churn the HCI literature warns about (Findlater &
        // McGrenere). Until it returns, no reason chips show (see `chips`), so the
        // user never sees a static order reshuffle into the ranked one.
        if !isDemo && Personalization.shared.rankSuggestions {
            let ranked = await ReasonSuggester.rank(
                targetId: target.id, limit: 6,
                seed: SeedData.reasons.map { (label: $0.0, canonical: $0.1) },
                container: AppDatabase.shared.container)
            withAnimation(.snappy) { suggestions = ranked }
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

    private func append(_ message: ChatMessage) {
        messages.append(message)
        guard !isDemo else { return }     // demo never persists
        ctx.insert(message)
        try? ctx.save()
    }

    // MARK: Answering — chip, typed, or voice

    private func handleChip(_ action: ChatAction) {
        switch action {
        case .reason(let label, let key): chooseReason(label: label, canonicalKey: key)
        case .proceed:                    proceed()
        case .pause:                      showingSitWith = true
        case .introspect:                 introspectMore()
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
        append(.init(targetId: target.id, role: ChatRole.user, kind: ChatKind.text,
                     text: text, isSensitive: target.isSensitive))
        // A longer typed reason is also a journal entry (0012 optional depth).
        if !isDemo, text.count >= 80 {
            let entry = JournalEntry(kind: "text", transcript: text, isSensitive: target.isSensitive)
            ctx.insert(entry); try? ctx.save()
        }
        answer(reasonText: text)
    }

    /// Record the reason for the eventual `Attempt`, then have the assistant reflect.
    private func answer(reasonText: String? = nil, label: String? = nil, canonicalKey: String? = nil) {
        pendingReasonLabel = label ?? reasonText
        pendingCanonicalKey = canonicalKey ?? reasonText.map { CanonicalTagger.tag($0) }
        introspectRound = 0
        let key = pendingCanonicalKey ?? "other"
        Task {
            thinking = true
            try? await Task.sleep(for: .milliseconds(450))
            thinking = false
            append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                         text: ChatDirector.reply(canonicalKey: key, target: target),
                         isSensitive: target.isSensitive))
            phase = .deciding
        }
    }

    private func introspectMore() {
        let key = pendingCanonicalKey ?? "other"
        guard let q = ChatDirector.followUp(canonicalKey: key, round: introspectRound) else { return }
        introspectRound += 1
        append(.init(targetId: target.id, role: ChatRole.assistant, kind: ChatKind.text,
                     text: q, isSensitive: target.isSensitive))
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
        answer(reasonText: transcript.isEmpty ? nil : transcript)
    }

    // MARK: Outcomes (mirror ReflectionView)

    /// Continue — a confirmed open. Deep-link back when we know the scheme (0016),
    /// stamping the cooldown so the re-fire doesn't re-intercept (0013).
    private func proceed() {
        guard !resolved else { return }
        resolved = true
        stopRecordingIfNeeded()
        logAttempt(outcome: Outcome.opened)
        if !isDemo {
            ReflectCooldown.stamp(target.id)
            if target.canDeepLink, let url = URL(string: target.urlScheme) {
                openURL(url) { _ in onFinish() }
                return
            }
        }
        onFinish()
    }

    /// Close — backed out without confirming an open. Still an attempt (carrying the
    /// reason if one was given); we just can't claim they didn't open it.
    private func closeChat() {
        guard !resolved else { return }
        resolved = true
        stopRecordingIfNeeded()
        logAttempt(outcome: Outcome.attempted)
        onFinish()
    }

    private func stopRecordingIfNeeded() {
        if recorder.isRecording { _ = recorder.stop() }
        recordingRel = nil
    }

    private func logAttempt(outcome: String) {
        guard !isDemo else { return }
        let attempt = Attempt(
            target: target,
            reasonId: nil,
            reasonLabel: pendingReasonLabel,
            canonicalKey: pendingCanonicalKey,
            outcome: outcome,
            startedAt: startedAt,
            secondsToDecide: Date().timeIntervalSince(startedAt),
            surface: surface
        )
        ctx.insert(attempt)
        try? ctx.save()
    }
}
