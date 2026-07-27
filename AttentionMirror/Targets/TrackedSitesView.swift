import SwiftUI
import SwiftData

/// Curate the **tracked sites** (0033): the domains and pages the Safari
/// extension intercepts. The web sibling of `TrackedAppsView` — rows list every
/// rule with a domain/page badge, swipe untracks (soft, keeps history), and the
/// add flow accepts a pasted URL or bare domain with a whole-domain vs
/// just-this-page choice (domain is the default, like the share sheet).
///
/// Every change republishes the rules to the App Group so the extension picks
/// it up on its next pull — no Safari settings round trip needed.
struct TrackedSitesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \WebTarget.sortOrder) private var sites: [WebTarget]

    @State private var showingAdd = false

    var body: some View {
        Form {
            if sites.isEmpty {
                Section {
                    Text("No sites yet. Add one here, or share a page from Safari and pick “Track in Attention Mirror.”")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.card)
            } else {
                Section {
                    ForEach(sites) { site in
                        row(site)
                            .swipeActions {
                                if site.isTracked {
                                    Button("Untrack", role: .destructive) { setTracked(site, false) }
                                } else {
                                    Button("Track") { setTracked(site, true) }.tint(Color.ink)
                                }
                            }
                    }
                } header: {
                    sectionHeader("Safari asks before opening these")
                } footer: {
                    Text("Untracking keeps your history and just stops the reflection prompt; swipe to turn it back on anytime.")
                }
                .listRowBackground(Color.card)
            }

            Section {
                Button { showingAdd = true } label: {
                    Label("Add a site", systemImage: "plus")
                }
            }
            .listRowBackground(Color.card)
        }
        .warmScreen()
        .navigationTitle("Sites you track")
        .inlineNavigationTitle()
        .sheet(isPresented: $showingAdd) {
            AddWebTargetView(nextSortOrder: sites.count) { publish() }
        }
    }

    @ViewBuilder
    private func row(_ site: WebTarget) -> some View {
        HStack(spacing: 12) {
            Image(systemName: site.matchScope == WebMatchScope.page ? "doc.text" : "globe")
                .frame(width: 28)
                .foregroundStyle(site.isTracked ? Color.ink : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(site.displayName)
                    .foregroundStyle(site.isTracked ? .primary : .secondary)
                if site.matchScope == WebMatchScope.page {
                    Text(site.path.isEmpty ? "This page only" : site.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let stats = todayLine(site) {
                    Text(stats)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(site.matchScope == WebMatchScope.page ? "Page" : "Domain")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.sand))
                .foregroundStyle(Color.ink)
        }
    }

    /// Today's mirror line per site: reaches (attempts via the interstitial
    /// hand-off) and time on the site (stitched visit slices). Sensitive sites
    /// never have visits (excluded end to end), so they show reaches only.
    private func todayLine(_ site: WebTarget) -> String? {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let id = site.id
        let reaches = (try? ctx.fetchCount(FetchDescriptor<Reach>(
            predicate: #Predicate { $0.webTarget?.id == id && $0.at >= startOfDay }
        ))) ?? 0
        let visits = (try? ctx.fetch(FetchDescriptor<WebVisit>(
            predicate: #Predicate { $0.webTarget?.id == id && $0.startedAt >= startOfDay }
        ))) ?? []
        let seconds = visits.reduce(0) { $0 + $1.seconds }

        var parts: [String] = []
        if reaches > 0 { parts.append(reaches == 1 ? "1 reach today" : "\(reaches) reaches today") }
        if seconds >= 60 {
            parts.append("\(Int(seconds / 60)) min on the site")
        } else if seconds >= 1 {
            parts.append("under a minute on the site")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func setTracked(_ site: WebTarget, _ tracked: Bool) {
        site.isTracked = tracked
        ctx.saveRecordingFailure()
        publish()
    }

    private func publish() {
        WebRulesPublisher.publish()
    }
}

/// Add a site by pasting a URL (or typing a bare domain). Domain scope is the
/// default; "just this page" keeps the path and matches only it.
private struct AddWebTargetView: View {
    let nextSortOrder: Int
    var onAdded: () -> Void

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var scope = WebMatchScope.domain
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("reddit.com or a full link", text: $input)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                        .urlKeyboard()
                        .focused($focused)
                } footer: {
                    Text("Paste a link or type a domain.")
                }
                .listRowBackground(Color.card)

                Section {
                    Picker("Track", selection: $scope) {
                        Text("The whole domain").tag(WebMatchScope.domain)
                        Text("Just this page").tag(WebMatchScope.page)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } footer: {
                    Text(scope == WebMatchScope.domain
                         ? "Every page on the site prompts a reflection."
                         : "Only this exact page prompts; the rest of the site is untouched.")
                }
                .listRowBackground(Color.card)
            }
            .warmScreen()
            .navigationTitle("Add a site")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(parsed == nil)
                }
            }
            .onAppear { focused = true }
        }
    }

    /// Accepts "reddit.com", "reddit.com/r/all", or a full URL.
    private var parsed: (host: String, path: String)? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme), let host = url.host, host.contains(".")
        else { return nil }
        return (WebTarget.normalizeHost(host), url.path)
    }

    private func add() {
        guard let (host, path) = parsed else { return }
        let rulePath = scope == WebMatchScope.page ? path : ""
        if let existing = WebTargetStore.shared.find(host: host, path: rulePath, scope: scope) {
            existing.isTracked = true
        } else {
            ctx.insert(WebTarget(host: host,
                                 displayName: host,
                                 matchScope: scope,
                                 path: rulePath,
                                 sortOrder: nextSortOrder))
        }
        ctx.saveRecordingFailure()
        onAdded()
        dismiss()
    }
}
