import SwiftUI
import SwiftData

/// Resolves a target id (from the App Intent / deep link / preview route) into a
/// `Target` and presents the reflection. The App Intent always supplies a concrete
/// app (0024) — there's no ambiguous/no-app case — so a missing target only happens
/// if the app was deleted, which falls back gracefully.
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
