import SwiftUI
import SwiftData

/// One chat bubble. User turns lean trailing (accent); the assistant leans leading
/// (neutral). The assistant's opening turn is a `statsCard` that mirrors the app's
/// "reached N× today" line and embeds a word-sized `Sparkline` (0005).
struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool { message.role == ChatRole.user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 44) }
            if message.kind == ChatKind.statsCard {
                StatsCardBubble(message: message)
            } else {
                textBubble
            }
            if !isUser { Spacer(minLength: 44) }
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
