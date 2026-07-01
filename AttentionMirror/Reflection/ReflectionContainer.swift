import SwiftUI
import SwiftData

/// Resolves a target id (from the App Intent / deep link / preview route) into a
/// `Target` and presents the reflection. If the id is nil the automation's App field
/// wasn't set (incomplete setup, 0024) — we show a picker that explains and lets the
/// user pick the app they opened, then reflect for it. A resolvable-but-missing target
/// (deleted app) falls back gracefully.
struct ReflectionContainer: View {
    let targetId: UUID?
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Target?     // set once the user picks in the incomplete-setup case

    var body: some View {
        Group {
            if let target = resolvedTarget {
                reflection(for: target)
            } else if targetId == nil {
                AppPickerView(onPick: { chosen = $0 }, onCancel: finish)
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

/// Shown when an automation fires without its App set (0024): a message that the
/// Shortcuts setup is incomplete, plus a pick-the-app list so the user can still
/// reflect this time, and a shortcut to Shortcuts to fix it properly.
private struct AppPickerView: View {
    var onPick: (Target) -> Void
    var onCancel: () -> Void

    @Environment(\.openURL) private var openURL
    @Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
    private var apps: [Target]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("This automation isn't finished — its **App** isn't set in Shortcuts, so we don't know which app you opened. Pick it below, or set the action's App in Shortcuts to skip this next time.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                if apps.isEmpty {
                    Section {
                        Text("No apps added yet — add one in Attention Mirror first.")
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

                Section {
                    Button {
                        if let url = URL(string: "shortcuts://automations") { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                }
            }
            .navigationTitle("Finish setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { onCancel() } }
            }
        }
    }
}
