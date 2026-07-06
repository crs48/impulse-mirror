import SwiftUI
import SwiftData

/// Presents whatever the pending reflection calls for (0031):
/// - `.app` — resolve the id into a `Target` and show its reflection (falls back
///   gracefully if the app was deleted).
/// - `.askApp` — the all-apps action fired: ask which app was opened, then reflect
///   for it. A tip card offers the per-app setup that skips the question.
/// - `.incompleteSetup` — the per-app action fired with no App selected: explain and
///   point at the fix (no reflection).
struct ReflectionContainer: View {
    let kind: PendingReflection.Kind
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Target?     // set once the user answers "which app?"

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else {
                switch kind {
                case .askApp:
                    AskAppView(onPick: pick, onCancel: finish)
                case .incompleteSetup:
                    SetupIncompleteView(onClose: finish)
                case .web(let id, let returnURL):
                    // 0033 — Safari-extension hand-off: reflect on the site.
                    if let web = resolvedWebTarget(id) {
                        WebReflectionView(target: web, returnURL: returnURL,
                                          startedAt: startedAt, surface: surface) { finish() }
                    } else {
                        missing
                    }
                case .app:
                    missing
                }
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
        guard case .app(let id) = kind else { return nil }
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private func resolvedWebTarget(_ id: UUID) -> WebTarget? {
        var d = FetchDescriptor<WebTarget>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    private func pick(_ target: Target) {
        // A pick proves the automation fired and this app triggered it — count it
        // toward the app's "✓ working" status like a per-app fire would.
        AutomationVerification.recordFired(targetId: target.id)
        chosen = target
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

/// The all-apps flow's first screen (0031): pick the app you opened to start the
/// reflection. The tip card below offers the per-app setup that skips this question.
private struct AskAppView: View {
    var onPick: (Target) -> Void
    var onCancel: () -> Void

    @Environment(\.openURL) private var openURL
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var apps: [Target]

    var body: some View {
        NavigationStack {
            List {
                if apps.isEmpty {
                    Section {
                        Text("No apps added yet. Add one in Attention Mirror first.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Section("Which app did you open?") {
                        ForEach(apps) { app in
                            Button { onPick(app) } label: {
                                Label(app.displayName, systemImage: app.sfSymbol)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }

                // A pro-tip callout, deliberately styled unlike the picker section
                // above: accent-tinted card, description first, then the button.
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Skip this step next time", systemImage: "lightbulb")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Text("Set up an automation for each app individually using the “Reflect Before Opening (Per App)” action. Reflections will then know the app automatically.")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(.secondary)
                        Button {
                            if let url = ShortcutsApp.automationsTab { openURL(url) }
                        } label: {
                            Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                    )
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Reflect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { onCancel() } }
            }
        }
    }
}

/// The per-app action fired with no App selected (0031): the setup is incomplete, so
/// say so and point at the fix. No reflection and no guessing.
private struct SetupIncompleteView: View {
    var onClose: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("This automation's “Reflect Before Opening (Per App)” action has no app selected, so the reflection can't start.")
                        .font(.system(.body, design: .rounded))
                    Text("In Shortcuts, tap the action and select the app this automation opens.")
                        .font(.system(.body, design: .rounded))
                    Button {
                        if let url = ShortcutsApp.automationsTab { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                } footer: {
                    Text("Prefer one automation for all your apps? Use the “Reflect Before Opening (All Apps)” action instead. It asks which app you opened each time.")
                }
            }
            .navigationTitle("Setup incomplete")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { onClose() } }
            }
        }
    }
}
