import SwiftUI
import SwiftData

/// Resolves a target id (from the App Intent / deep link / preview route) into a
/// `Target` and presents `ReflectionView`. If the id is nil the automation wasn't
/// linked to an app (0024) — we show a graceful hint, never a chooser. Falls back
/// gracefully if the target no longer exists.
struct ReflectionContainer: View {
    let targetId: UUID?
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else if targetId == nil {
                unlinked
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
        guard let id = targetId else { return nil }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    /// The automation fired with no app set — tell the user how to fix it, don't guess.
    private var unlinked: some View {
        VStack(spacing: 16) {
            Image(systemName: "link.badge.plus").font(.largeTitle).foregroundStyle(.secondary)
            Text("This automation isn't linked to an app yet.")
                .font(.system(.headline, design: .rounded))
                .multilineTextAlignment(.center)
            Text("Open Attention Mirror to set up the app, or set the action's App in Shortcuts.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Close") { finish() }.buttonStyle(.borderedProminent)
        }
        .padding()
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
