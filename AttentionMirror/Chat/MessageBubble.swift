import SwiftUI
import SwiftData

/// One chat bubble. User turns lean trailing (accent); the assistant leans leading
/// (neutral). The assistant's opening turn is a `statsCard` that mirrors the app's
/// "reached N× today" line and embeds a word-sized `Sparkline` (0005).
struct MessageBubble: View {
    let message: ChatMessage
    // Rewind (0026): a user answer can be tapped to step the chat back to the
    // question it answered. `showRewindHint` marks the latest answer with a quiet
    // "Tap to change" so the gesture is discoverable.
    var canRewind: Bool = false
    var showRewindHint: Bool = false
    var onRewind: () -> Void = {}

    private var isUser: Bool { message.role == ChatRole.user }
    private var rewindable: Bool { canRewind && isUser }

    @State private var showResearch = false

    var body: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 3) {
            bubbleRow
            if showRewindHint {
                Button(action: onRewind) {
                    Label("Tap to change", systemImage: "arrow.uturn.backward")
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .accessibilityHint("Rewinds the conversation to re-answer this")
            }
            if let research { researchAffordance(research) }   // 0028 — quiet "why we ask"
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    /// The tree's research grounding, but only on its **opening** assistant turn and
    /// only if it has any (0028) — so the "why we ask" appears once, gently.
    private var research: DialogueTree.Research? {
        guard message.role == ChatRole.assistant, let key = message.actionKey,
              !key.hasPrefix("probe:"), let colon = key.firstIndex(of: ":") else { return nil }
        let treeId = String(key[..<colon]), nodeId = String(key[key.index(after: colon)...])
        guard let tree = DialogueCatalog.tree(id: treeId), let r = tree.research,
              nodeId == tree.entry else { return nil }
        return r
    }

    /// A small ⓘ that reveals the mechanic + redirect + a "Learn more" link on tap.
    /// Off by default; never expands itself — the research is linked, not lectured.
    @ViewBuilder private func researchAffordance(_ r: DialogueTree.Research) -> some View {
        Button { withAnimation(.snappy) { showResearch.toggle() } } label: {
            Label(showResearch ? "Hide" : "Why we ask", systemImage: "info.circle")
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        if showResearch {
            VStack(alignment: .leading, spacing: 6) {
                Text(r.mechanic)
                Text(r.move)
                if let url = URL(string: r.source) {
                    Link("Learn more", destination: url).font(.system(.caption2, design: .rounded))
                }
            }
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: 300, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var bubbleRow: some View {
        if message.kind == ChatKind.probe {
            // 0025 — a labeled card, not a bare number; 0026 — tap to re-open the probe.
            AnsweredProbeBubble(message: message, rewindable: rewindable, onRewind: onRewind)
        } else {
            HStack {
                if isUser { Spacer(minLength: 44) }
                if message.kind == ChatKind.statsCard {
                    StatsCardBubble(message: message)
                } else {
                    textBubble.rewindTap(rewindable, onRewind)
                }
                if !isUser { Spacer(minLength: 44) }
            }
        }
    }

    private var textBubble: some View {
        HStack(spacing: 6) {
            if message.kind == ChatKind.voice {
                Image(systemName: "waveform")
                    .font(.caption)
                    .foregroundStyle(isUser ? Color.white.opacity(0.85) : Color.secondary)
            }
            Text(message.text)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(isUser ? Color.white : Color.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            isUser ? Color.accentColor : Color(.secondarySystemBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .textSelection(.enabled)
    }
}

/// A logged probe answer, rendered inline as a clean labeled card (0025) — the
/// signal's name + icon, the value, and a mini meter — so the transcript shows
/// *"Energy · 2/5"* with a little bar rather than a bare "2/5". User-side (accent),
/// since it's your answer; persists in the thread like any other turn.
private struct AnsweredProbeBubble: View {
    let message: ChatMessage
    var rewindable: Bool = false        // 0026 — tap the card to re-open this probe
    var onRewind: () -> Void = {}

    private var probe: Probe? {
        guard let key = message.actionKey, key.hasPrefix("probe:") else { return nil }
        return ProbeCatalog.probe(String(key.dropFirst("probe:".count)))
    }

    // 0027 — label/icon + meter live in `ProbeWidgetRegistry` (one wiring table).
    private var display: (name: String, symbol: String) {
        ProbeWidgetRegistry.display(signalKey: probe?.signalKey ?? "")
    }

    /// A fill meter only makes sense for the continuous/scale widgets.
    private var meterValue: Double? {
        guard let kind = probe?.kind, ProbeWidgetRegistry.showsMeter(kind) else { return nil }
        return message.value
    }

    var body: some View {
        HStack {
            Spacer(minLength: 44)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: display.symbol).font(.caption).foregroundStyle(.white.opacity(0.9))
                    Text(display.name)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 10)
                    Text(message.text)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                }
                if let v = meterValue {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.25))
                            Capsule().fill(.white).frame(width: max(6, g.size.width * max(0, min(1, v))))
                        }
                    }
                    .frame(height: 6)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: 250, alignment: .leading)
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .rewindTap(rewindable, onRewind)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(display.name): \(message.text)")
    }
}

/// The assistant's opening turn: today's count + a sparkline of recent opens for
/// this app. Loads its trend off the main actor (the count line is precomputed
/// into `message.text`).
private struct StatsCardBubble: View {
    let message: ChatMessage
    @State private var spark: [Int] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message.text)
                .font(.system(.callout, design: .rounded).weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if spark.contains(where: { $0 > 0 }) {
                Sparkline(values: spark, height: 26, tint: .secondary)
                Text("Opens over the last few weeks")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task { await load() }
    }

    private func load() async {
        let targetId = message.targetId
        let container = AppDatabase.shared.container
        spark = await Task.detached(priority: .utility) {
            let ctx = ModelContext(container)
            let cal = Calendar.current
            let all = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate { $0.target?.id == targetId }))) ?? []
            let byDay = Dictionary(grouping: all, by: { cal.startOfDay(for: $0.startedAt) })
            let today = cal.startOfDay(for: Date())
            return (0..<21).reversed().compactMap { offset -> Int? in
                guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
                return (byDay[day] ?? []).count
            }
        }.value
    }
}

/// Three-dot "assistant is composing" indicator — covers the brief Director delay
/// (and any on-device model latency once the Foundation Models rung lands).
struct TypingIndicator: View {
    @State private var lit = 0

    var body: some View {
        HStack {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .frame(width: 7, height: 7)
                        .foregroundStyle(.secondary)
                        .opacity(lit == i ? 1 : 0.3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(Color(.secondarySystemBackground), in: Capsule())
            Spacer(minLength: 44)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(320))
                lit = (lit + 1) % 3
            }
        }
        .accessibilityLabel("Composing")
    }
}

private extension View {
    /// Make just the bubble tap-to-rewind when `active` (0026) — a precise hit area
    /// on the visible bubble, not the full row, so an empty-space tap can't rewind.
    @ViewBuilder func rewindTap(_ active: Bool, _ action: @escaping () -> Void) -> some View {
        if active {
            contentShape(Rectangle())
                .onTapGesture(perform: action)
                .accessibilityHint("Double tap to change this answer")
        } else {
            self
        }
    }
}
