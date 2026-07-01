import SwiftUI
import SwiftData

/// Resolves a target id (from the App Intent / deep link / preview route) into a
/// `Target` and presents the reflection. If the id is nil the automation didn't tell
/// us which app (a multi-app automation, or the generic action with no App set) — so
/// we open the chat and let its **first prompt disambiguate** ("Which app were you
/// reaching for?", 0024), then continue as the normal per-app reflection. Falls back
/// gracefully if the target no longer exists.
struct ReflectionContainer: View {
    let targetId: UUID?
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Target?     // set once the user disambiguates

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else if targetId == nil {
                // Ambiguous app → the chat opens on a "which app?" turn (no picker screen).
                AppDisambiguationView(onPick: { chosen = $0 }, onCancel: finish)
            } else {
                missing
            }
        }
    }

    /// The chat surface is the default (0018); `-legacyReflection` forces the
    /// original screen. Both share the same intercept seam and outcomes.
    @ViewBuilder
    private func reflection(for target: Target) -> some View {
        switch ReflectionExperience.current {
        case .chat:
            ReflectionChatView(target: target, startedAt: startedAt, surface: surface) { finish() }
        case .classic:
            ReflectionView(target: target, startedAt: startedAt, surface: surface) { finish() }
        }
    }

    private var resolvedTarget: Target? {
        if let chosen { return chosen }
        guard let id = targetId else { return nil }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private var missing: some View {
        VStack(spacing: 16) {
            Image(systemName: "questionmark.circle").font(.largeTitle).foregroundStyle(.secondary)
            Text("Couldn't find that app.").font(.system(.headline, design: .rounded))
            Button("Close") { finish() }.buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func finish() {
        ReflectionRouter.shared.clear()
        dismiss()
    }
}

/// The chat's opening turn when we don't know which app fired (0024): the assistant
/// asks "Which app were you reaching for?" and the tracked apps are the reply chips.
/// Picking one hands the real per-app chat its `Target`. Styled to match
/// `ReflectionChatView` so it reads as the first message of the same conversation.
private struct AppDisambiguationView: View {
    var onPick: (Target) -> Void
    var onCancel: () -> Void

    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var apps: [Target]

    // A transient assistant bubble (never persisted) for the opening question.
    @State private var question = ChatMessage(
        targetId: UUID(), role: ChatRole.assistant, kind: ChatKind.text,
        text: "Which app were you reaching for?")

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if apps.isEmpty { emptyState } else { transcript }
        }
        .background(Color(.systemBackground))
        .floatingBottomBar {
            if !apps.isEmpty {
                RecommendationDock(chips: appChips, onChip: handle)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
            Text("Reflect")
                .font(.system(.headline, design: .rounded).weight(.semibold))
            Spacer()
            Button { onCancel() } label: {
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
        ScrollView {
            LazyVStack(spacing: 8) {
                MessageBubble(message: question)
                Color.clear.frame(height: 1)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal)
            .padding(.top, 8)
        }
        .defaultScrollAnchor(.bottom)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "square.grid.2x2").font(.largeTitle).foregroundStyle(.secondary)
            Text("No apps to reflect on yet.")
                .font(.system(.headline, design: .rounded))
            Text("Add an app in Attention Mirror first, then this will know which one you opened.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Close") { onCancel() }.buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding()
    }

    private var appChips: [ReplyChip] {
        apps.map { ReplyChip(label: $0.displayName, action: .pickApp($0.id), symbol: $0.sfSymbol) }
    }

    private func handle(_ action: ChatAction) {
        guard case .pickApp(let id) = action, let target = apps.first(where: { $0.id == id }) else { return }
        onPick(target)
    }
}
