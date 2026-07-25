import SwiftUI
import SwiftData

/// The reflection screen (0005, redesigned): asks "Why are you reaching for <app>?",
/// then takes a voice-first answer — a central mic that records a reflection in
/// place — or a tap on a reason button. Either answer leads to `ReflectionStatsView`
/// (today's count + reason breakdown), where the user opens the app, takes a pause
/// (the sit-with timer), or backs out via the top chevron.
struct ReflectionView: View {
    let target: Target
    let startedAt: Date
    var surface: String = "appIntent"
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]

    @State private var addingReason = false
    @State private var newReasonText = ""
    @FocusState private var addFocused: Bool

    @State private var recorder = JournalRecorder.shared
    @State private var recordingRel: String?
    @State private var recordStatus = ""

    // The answer is captured, then we show the weekly-stats screen before opening.
    @State private var pendingReason: Reason?
    @State private var showingStats = false
    @State private var showingSitWith = false
    @State private var resolved = false   // guards against logging the same reach twice
    @State private var reasonPickTick = 0 // 0030 — bumps on a reason tap so the .selection haptic fires

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ZStack {
            if showingStats {
                ReflectionStatsView(
                    target: target,
                    onOpen: { proceed(reason: pendingReason) },
                    onPause: { showingSitWith = true }
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                reflectionBody.transition(.opacity)
            }
        }
        .animation(.snappy, value: showingStats)
        .overlay(alignment: .topLeading) {
            // Escape hatch: close the reflection and return to the app's home list.
            Button { closeReflection() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .compatFullScreenCover(isPresented: $showingSitWith) {
            // Ending the pause (tap or timer-complete) returns to the stats screen
            // underneath — it does NOT close the reflection.
            SitWithFlow(onLeave: { showingSitWith = false })
        }
    }

    private var reflectionBody: some View {
        VStack(spacing: 0) {
            // Top — the question + voice-first reflection
            VStack(spacing: 28) {
                Text("Why are you reaching for \(target.displayName)?")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                micSection
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .background(Color.platformBackground)

            // Bottom — pick a reason instead (thumb zone)
            VStack(spacing: 12) {
                Text("Or pick a reason")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                reasonGrid
                if addingReason {
                    TextField("Why, in your words…", text: $newReasonText)
                        .textFieldStyle(.roundedBorder)
                        .focused($addFocused)
                        .submitLabel(.go)
                        .onSubmit(addCustomReason)
                }
            }
            .padding()
            .background(Color.platformBackground)
        }
    }

    // MARK: Voice — records in place

    private var micSection: some View {
        VStack(spacing: 12) {
            Button { toggleRecording() } label: {
                Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 100, height: 100)
                    .background(Circle().fill(recorder.isRecording ? Color.red : Color.accentColor))
                    .symbolEffect(.pulse, isActive: recorder.isRecording)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact, trigger: recorder.isRecording)

            Text(recorder.isRecording ? "Recording… tap to stop" : "Record a reflection")
                .font(.system(.callout, design: .rounded))
                .foregroundStyle(.secondary)

            if !recordStatus.isEmpty {
                Text(recordStatus)
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: Reasons

    private var reasonGrid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            // Fast path stays capped (0003 choice-overload caution).
            ForEach(Array(reasons.prefix(6))) { reason in
                // 0030 — bump the tick on the tap; the single grid-level `.sensoryFeedback`
                // below fires the tick. (A per-button modifier on a shared trigger would
                // fire once per button; the previous `trigger: false` never fired at all.)
                Button { reasonPickTick &+= 1; chooseReason(reason) } label: {
                    GlassControl(shape: RoundedRectangle(cornerRadius: Theme.corner)) {
                        Text(reason.label)
                            .font(.system(.callout, design: .rounded).weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                }
                .buttonStyle(.plain)
            }

            // Inline quick-add (0003): type → canonical-tagged → saved → selected.
            if !addingReason {
                Button { addingReason = true; addFocused = true } label: {
                    RoundedRectangle(cornerRadius: Theme.corner)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                        .foregroundStyle(.secondary)
                        .overlay {
                            Label("Add reason", systemImage: "plus")
                                .font(.system(.callout, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        .frame(height: 52)
                }
                .buttonStyle(.plain)
            }
        }
        // 0030 — one grid-level tick (not per-button), fired by the reason-tap counter.
        .sensoryFeedback(.selection, trigger: reasonPickTick)
    }

    // MARK: Recording

    private func toggleRecording() {
        if recorder.isRecording {
            chooseReason(nil)           // stop → save (finishActiveRecording) → stats
        } else {
            startRecording()
        }
    }

    private func startRecording() {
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

    /// Stop and persist any in-flight recording before we leave the screen, so a
    /// voice reflection is never lost whether the user taps stop or a reason button.
    private func finishActiveRecording() {
        guard recorder.isRecording else { return }
        let duration = recorder.stop()
        defer { recordingRel = nil }
        guard !isDemo, let rel = recordingRel else { return }
        let entry = JournalEntry(kind: "audio", fileRelPath: rel, durationSec: duration,
                                 isSensitive: target.isSensitive)
        ctx.insert(entry)
        ctx.saveRecordingFailure()
        transcribe(entry, rel: rel)
    }

    private func transcribe(_ entry: JournalEntry, rel: String) {
        let id = entry.id
        entry.transcriptStatus = "transcribing"
        Task.detached {
            let url = JournalRecorder.url(forRelPath: rel)
            let text = await Transcriber.transcribe(url)
            await MainActor.run {
                let ctx = AppDatabase.shared.context
                var d = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == id }); d.fetchLimit = 1
                if let e = try? ctx.fetch(d).first {
                    e.transcript = text
                    e.transcriptStatus = text == nil ? "deferred" : "done"
                    ctx.saveRecordingFailure()
                }
            }
        }
    }

    // MARK: Outcomes

    /// Onboarding's demo runs the real UI but logs nothing and never leaves the
    /// app (0011) — so the demo doesn't pollute the mirror or deep-link away.
    private var isDemo: Bool { surface == "onboardingDemo" }

    /// The user answered (reason tap or recording). Persist any voice memo, then
    /// show the weekly-stats screen — the open/pause decision is made there.
    private func chooseReason(_ reason: Reason?) {
        finishActiveRecording()
        guard !isDemo else { onFinish(); return }   // demo: no stats screen, no logging
        pendingReason = reason
        showingStats = true
    }

    /// The top chevron — closed without confirming an open. Still an attempt (carrying
    /// the reason if one was picked); we just can't claim they didn't open it.
    private func closeReflection() {
        guard !resolved else { return }
        resolved = true
        finishActiveRecording()              // stop + save any in-flight recording, free the mic
        log(outcome: Outcome.attempted, reason: pendingReason)
        onFinish()
    }

    private func proceed(reason: Reason?) {
        guard !resolved else { return }
        resolved = true
        finishActiveRecording()              // persist any voice reflection first
        log(outcome: Outcome.opened, reason: reason)
        if !isDemo {
            RetriggerGuard.stamp(target.id)   // grace window regardless of deep-link (0013)
            // Deep-link back only when we know the app's scheme (0016); a tracked but
            // scheme-less app still stamps the cooldown above, then just gets out of the way.
            if target.canDeepLink, let url = URL(string: target.urlScheme) {
                DeepLinkEcho.stamp(target.id)   // the re-fire we cause is this same reach (0035)
                openURL(url) { _ in onFinish() }
                return
            }
        }
        onFinish()
    }

    /// One gesture (0003): create a canonically-tagged custom reason, persist it for
    /// next time, and select it (proceed). No-ops in the demo.
    private func addCustomReason() {
        let text = newReasonText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { addingReason = false; return }
        let reason = Reason(label: text,
                            canonicalKey: CanonicalTagger.tag(text),
                            sortOrder: (reasons.map(\.sortOrder).max() ?? 0) + 1,
                            isSeed: false)
        if !isDemo { ctx.insert(reason); ctx.saveRecordingFailure() }
        newReasonText = ""
        addingReason = false
        chooseReason(reason)
    }

    private func log(outcome: String, reason: Reason?) {
        guard !isDemo else { return }   // demo never persists
        let attempt = Attempt(
            target: target,
            reasonId: reason?.id,
            reasonLabel: reason?.label,
            canonicalKey: reason?.canonicalKey,
            outcome: outcome,
            startedAt: startedAt,
            secondsToDecide: Date().timeIntervalSince(startedAt),
            surface: surface
        )
        ctx.insert(attempt)
        ctx.saveRecordingFailure()
    }
}
