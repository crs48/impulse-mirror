#if os(macOS)
import SwiftUI
import SwiftData
import AppKit

/// The Mac add-target surface (0034): instead of iOS's URL-scheme catalog, list
/// what's actually installed (/Applications and the system apps) and track by
/// **bundle identifier** — the key `MacActivationObserver` matches on. Toggling
/// mirrors `TrackedAppsView`'s semantics: untracking keeps the row + history.
struct MacAppPicker: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Target.sortOrder) private var targets: [Target]

    @State private var installed: [InstalledApp] = []
    @State private var search = ""

    private var trackedIds: Set<String> {
        Set(targets.filter { $0.isTracked }.compactMap(\.bundleIdentifier))
    }

    private var filtered: [InstalledApp] {
        guard !search.isEmpty else { return installed }
        return installed.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            Section {
                ForEach(filtered) { app in
                    row(app)
                }
            } footer: {
                // 0094 — true at every cooldown: not "the moment", and not each time.
                Text("Impulse Mirror asks \"why are you opening this?\" when an app you track comes forward. You choose how often in Settings, under Cooldown. Nothing is blocked. The question is the whole intervention.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Apps You Track")
        .searchable(text: $search, prompt: "Search installed apps")
        .task { installed = InstalledApps.scan() }
    }

    private func row(_ app: InstalledApp) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: app.icon)
                .resizable().frame(width: 24, height: 24)
            Text(app.name)
            Spacer()
            Toggle("", isOn: Binding(
                get: { trackedIds.contains(app.bundleId) },
                set: { on in setTracked(app, on) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
        }
    }

    private func setTracked(_ app: InstalledApp, _ on: Bool) {
        if let existing = targets.first(where: { $0.bundleIdentifier == app.bundleId }) {
            existing.isTracked = on           // keep the row + attempts (0016)
            // As on iOS: an app turned back on starts afresh, cooldown included (0094).
            if !on { Target.pruneResidue(for: existing.id) }
        } else if on {
            let maxOrder = targets.map(\.sortOrder).max() ?? -1
            ctx.insert(Target(displayName: app.name, urlScheme: "",
                              sfSymbol: "macwindow", sortOrder: maxOrder + 1,
                              bundleIdentifier: app.bundleId))
        }
        try? ctx.save()
    }
}

struct InstalledApp: Identifiable {
    var id: String { bundleId }
    let name: String
    let bundleId: String
    let url: URL
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
}

/// Enumerate launchable apps. Reading /Applications' directory listing and each
/// bundle's Info.plist works in the sandbox (world-readable); we skip anything
/// without a bundle identifier and ourselves.
enum InstalledApps {
    static func scan() -> [InstalledApp] {
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Applications"),
        ]
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        for root in roots {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil)) ?? []
            for url in entries where url.pathExtension == "app" {
                guard let bundle = Bundle(url: url),
                      let id = bundle.bundleIdentifier,
                      id != Bundle.main.bundleIdentifier,
                      !seen.contains(id) else { continue }
                seen.insert(id)
                let name = (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (bundle.infoDictionary?["CFBundleName"] as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                apps.append(InstalledApp(name: name, bundleId: id, url: url))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
#endif
