import SwiftUI
import SwiftData
import WebKit

/// The opt-in in-app "mindful browser" (0002): full navigation control via
/// `WKNavigationDelegate`, so visiting a watched site triggers the same reflection
/// — fully on-device, the most private surface (good for NSFW). Web reflections
/// are logged with `surface = "inAppBrowser"` and no raw host for sensitive sites.
struct MindfulBrowserView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \WebTarget.createdAt) private var watched: [WebTarget]

    @State private var address = ""
    @State private var loadURL: URL?
    @State private var navToken = 0                  // forces a (re)load even for the same URL
    @State private var cleared: Set<String> = []     // hosts allowed for this session
    @State private var pending: PendingWebReflection?
    @State private var showingAddSite = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search or enter a site", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(go)
                Button("Go", action: go)
            }
            .padding(8)

            if loadURL == nil {
                ContentUnavailableView {
                    Label("Mindful browser", systemImage: "globe")
                } description: {
                    Text("Browse here and we'll pause you before your watched sites. Everything stays on your device.")
                } actions: {
                    Button("Add a watched site") { showingAddSite = true }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                WebView(url: loadURL, token: navToken, match: shouldIntercept) { url, match in
                    pending = PendingWebReflection(url: url, host: match.host, isSensitive: match.isSensitive)
                }
            }
        }
        .navigationTitle("Browser")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingAddSite = true } label: { Image(systemName: "eye") }
                    .accessibilityLabel("Watched sites")
            }
        }
        .sheet(isPresented: $showingAddSite) { AddWatchedSiteView() }
        .sheet(item: $pending) { p in
            WebReflectionView(host: p.host, isSensitive: p.isSensitive) { proceed in
                if proceed { cleared.insert(p.host); loadURL = p.url; navToken += 1 }
                pending = nil
            }
            .presentationDetents([.medium])
        }
    }

    private func go() {
        let raw = address.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return }
        let str = raw.contains("://") ? raw : "https://\(raw)"
        loadURL = URL(string: str)
        navToken += 1
    }

    /// Returns the matching watched site if this URL should be intercepted (and
    /// isn't already cleared this session).
    private func shouldIntercept(_ url: URL) -> WebTarget? {
        guard let host = url.host()?.lowercased() else { return nil }
        guard let match = watched.first(where: { host == $0.host || host.hasSuffix(".\($0.host)") }) else { return nil }
        return cleared.contains(match.host) ? nil : match
    }

}

private struct PendingWebReflection: Identifiable {
    let id = UUID()
    let url: URL
    let host: String
    let isSensitive: Bool
}

// MARK: - WKWebView wrapper

private struct WebView: UIViewRepresentable {
    let url: URL?
    let token: Int
    let match: (URL) -> WebTarget?
    let onIntercept: (URL, WebTarget) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(match: match, onIntercept: onIntercept) }

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.match = match
        context.coordinator.onIntercept = onIntercept
        // Reload whenever the URL changes OR the nav token bumps (e.g. after the
        // user clears a reflection), since the URL value alone may be unchanged.
        if let url, context.coordinator.lastToken != token || web.url != url {
            context.coordinator.lastToken = token
            web.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var match: (URL) -> WebTarget?
        var onIntercept: (URL, WebTarget) -> Void
        var lastToken = -1
        init(match: @escaping (URL) -> WebTarget?, onIntercept: @escaping (URL, WebTarget) -> Void) {
            self.match = match; self.onIntercept = onIntercept
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url, let hit = match(url) {
                decisionHandler(.cancel)   // pause this navigation
                let captured = lastToken
                // Discard if the user navigated again before this ran (stale).
                DispatchQueue.main.async { if self.lastToken == captured { self.onIntercept(url, hit) } }
            } else {
                decisionHandler(.allow)
            }
        }
    }
}

// MARK: - Web reflection + add site

private struct WebReflectionView: View {
    let host: String
    let isSensitive: Bool
    var onDecision: (_ proceed: Bool) -> Void

    @Environment(\.modelContext) private var ctx
    @Query(sort: \Reason.sortOrder) private var reasons: [Reason]
    private let startedAt = Date()

    var body: some View {
        VStack(spacing: 14) {
            Text(isSensitive ? "A private site" : host)
                .font(.system(.title2, design: .rounded).weight(.semibold))
            Text("Why are you opening this?").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Array(reasons.prefix(6))) { r in
                    Button { log(r); onDecision(true) } label: {
                        Text(r.label).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                }
            }
            HStack {
                Button("Continue") { log(nil); onDecision(true) }.buttonStyle(.borderedProminent)
                Button("Never mind") { log(nil, dismissed: true); onDecision(false) }.tint(.secondary)
            }
        }
        .padding()
    }

    private func log(_ reason: Reason?, dismissed: Bool = false) {
        // Sensitive sites store no raw host (0002 privacy mode).
        let attempt = Attempt(
            target: nil, reasonId: reason?.id, reasonLabel: reason?.label,
            canonicalKey: reason?.canonicalKey,
            outcome: dismissed ? Outcome.dismissed : Outcome.opened,
            startedAt: startedAt, secondsToDecide: Date().timeIntervalSince(startedAt),
            surface: "inAppBrowser"
        )
        ctx.insert(attempt)
        try? ctx.save()
    }
}

private struct AddWatchedSiteView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WebTarget.createdAt) private var watched: [WebTarget]
    @State private var host = ""
    @State private var name = ""
    @State private var isSensitive = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Watched sites") {
                    if watched.isEmpty { Text("None yet").foregroundStyle(.secondary) }
                    ForEach(watched) { w in
                        HStack {
                            Label(w.displayName, systemImage: w.isSensitive ? "lock" : "globe")
                            Spacer()
                            Text(w.host).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in idx.forEach { ctx.delete(watched[$0]) }; try? ctx.save() }
                }
                Section("Add a site") {
                    TextField("Host (e.g. reddit.com)", text: $host)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Name", text: $name)
                    Toggle("Private / sensitive", isOn: $isSensitive)
                    Button("Add") { add() }.disabled(host.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Watched sites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func add() {
        let h = host.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "www.", with: "")
        let n = name.trimmingCharacters(in: .whitespaces)
        ctx.insert(WebTarget(host: h, displayName: n.isEmpty ? h : n, isSensitive: isSensitive))
        try? ctx.save()
        host = ""; name = ""; isSensitive = false
    }
}
