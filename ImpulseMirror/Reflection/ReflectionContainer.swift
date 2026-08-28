import SwiftUI
import SwiftData

/// Presents whatever the pending reflection calls for (0031):
/// - `.app` — resolve the id into a `Target` and show its reflection (falls back
///   gracefully if the app was deleted).
/// - `.incompleteSetup` — the per-app action fired with no App selected: explain and
///   point at the fix (no reflection).
struct ReflectionContainer: View {
    let kind: PendingReflection.Kind
    let startedAt: Date
    var surface: String = "appIntent"
    var mode: ReflectionMode = .beforeOpening

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else {
                switch kind {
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

    /// The quick single-question capture — the one reflection surface (0037; the chat
    /// and classic surfaces were retired once this became the committed direction).
    @ViewBuilder
    private func reflection(for target: Target) -> some View {
        QuickReflectionView(target: target, startedAt: startedAt, surface: surface,
                            reflectionMode: mode) { finish() }
    }

    private var resolvedTarget: Target? {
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

/// The per-app action fired with no App selected (0031): the setup is incomplete, so
/// say so and point at the fix. No reflection and no guessing.
private struct SetupIncompleteView: View {
    var onClose: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("This automation's “Reflect Before Opening” action has no app selected, so the reflection can't start.")
                        .font(.system(.body, design: .rounded))
                    Text("In Shortcuts, tap the action and select the app this automation opens.")
                        .font(.system(.body, design: .rounded))
                    Button {
                        if let url = ShortcutsApp.automationsTab { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                }
            }
            .utilityGround()   // 0060: same flow, same ground
            .navigationTitle("Setup Incomplete")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { onClose() } }
            }
        }
    }
}
