import SwiftUI
import SwiftData

/// Resolves a target id (from the App Intent / deep link / preview route) into a
/// `Target` and presents `ReflectionView`. In quick mode (0013) the id may be nil,
/// so it shows a "which app?" chooser first. Falls back gracefully if the target
/// no longer exists.
struct ReflectionContainer: View {
    let targetId: UUID?
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Target?

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else if targetId == nil {
                WhichAppView(onPick: { chosen = $0 }, onOther: {
                    // Unlisted app: grace window so re-opening it doesn't re-intercept (0013), then get out of the way.
                    ReflectCooldown.stampAny()
                    finish()
                })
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
