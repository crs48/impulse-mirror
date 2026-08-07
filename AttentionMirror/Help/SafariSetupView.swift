import SwiftUI
import SwiftData

/// The Safari-extension enablement walkthrough (0033), the web sibling of
/// `AppSetupView`. Enabling lives in Settings (a place we can't deep-link into
/// precisely) and iOS offers **no API to ask whether the extension is on** —
/// so the guide ends in a live check: visit a tracked site in Safari, come
/// back, and the handler's contact stamp flips this screen to "✓ working"
/// (`WebExtensionVerification`, mirroring `AutomationVerification`).
struct SafariSetupView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<WebTarget> { $0.isTracked }, sort: \WebTarget.sortOrder)
    private var sites: [WebTarget]

    @State private var lastContact = WebExtensionVerification.lastContact()

    var body: some View {
        List {
            Section {
                #if os(macOS)
                // Mac Safari (0034): no Settings-app scavenger hunt — the app can
                // open Safari's extension preferences directly.
                step(1, "Click the button below, then turn on **Attention Mirror** in Safari's extension list.")
                step(2, "Visit a site you track. When Safari asks, choose **Always Allow** for that site — the reflection prompt only runs where you allow it.")
                Button {
                    MacExtensionMessenger.openSafariExtensionPreferences()
                } label: {
                    Label("Open Safari extension settings", systemImage: "safari")
                }
                #else
                step(1, "Open **Settings → Apps → Safari → Extensions** (on older iOS: Settings → Safari → Extensions).")
                step(2, "Tap **Attention Mirror** and allow the extension.")
                step(3, "Visit a site you track. When Safari asks, choose **Always Allow** for that site — the reflection prompt only runs where you allow it.")
                #endif
            } header: {
                Text("Turn it on once")
            } footer: {
                Text("Attention Mirror only acts on sites you have a mirror for, and nothing about your browsing ever leaves this device.")
            }

            Section {
                statusRow
                if let first = sites.first, let url = URL(string: "https://\(first.host)") {
                    Button {
                        openURL(url)
                    } label: {
                        Label("Test with \(first.displayName)", systemImage: "safari")
                    }
                }
            } header: {
                Text("Check it works")
            } footer: {
                Text(sites.isEmpty
                     ? "Track a site first (Settings → Sites you track, or share a page from Safari)."
                     : "Open a tracked site in Safari — you should see “why are you opening this?” — then come back here.")
            }
        }
        .utilityGround()   // 0060 phase 4: the ground only; Form/List structure stays
        .navigationTitle("Safari extension")
        .inlineNavigationTitle()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { lastContact = WebExtensionVerification.lastContact() }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if let lastContact {
            Label {
                Text("Working — Safari checked in \(lastContact.formatted(.relative(presentation: .named)))")
            } icon: {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Tokens.textSecondary)
            }
            .font(.system(.subheadline, design: .rounded))
        } else {
            Label {
                Text("Waiting for Safari's first check-in…")
            } icon: {
                // 0066 — not a spinner. This waits on an external event with
                // no known duration, so a wheel would spin for minutes and say
                // nothing; the glyph says "waiting" without pretending to
                // measure it.
                Image(systemName: "clock")
                    .foregroundStyle(Tokens.textTertiary)
            }
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(.secondary)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.amLabel)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Tokens.chip))
                .foregroundStyle(Tokens.onChip)
            Text(.init(text))
                .font(.system(.subheadline, design: .rounded))
        }
        .padding(.vertical, 2)
    }
}
