import SwiftUI
import SwiftData

/// Add a *custom* target app — name + URL scheme + SF Symbol. Common apps live in
/// `TrackedAppsView`/onboarding (one-tap to add); this is the form for anything not
/// listed. The scheme is optional (0031): it only powers the return trip, so an app
/// without one still reflects — it just can't auto-return. We suggest a scheme from
/// the typed name and let the user test it before saving.
struct AddTargetView: View {
    let nextSortOrder: Int
    /// Handed the created target so the caller can route into its setup (0031).
    var onSaved: ((Target) -> Void)? = nil

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var name = ""
    @State private var scheme = ""
    @State private var symbol = "app.dashed"
    @State private var isSensitive = false

    /// A scheme we recognize for the typed name (the hard part of adding a custom app).
    private var suggestedScheme: String? {
        guard scheme.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return SchemeRegistry.suggestScheme(forName: name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("URL scheme (optional, e.g. instagram://)", text: $scheme)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                    TextField("SF Symbol", text: $symbol)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                } header: {
                    Text("Details")
                } footer: {
                    Text("The URL scheme sends you back to the app after you choose to open it. Leave it blank if you don't know it — the reflection still works, you just won't be sent back automatically.")
                }
                .listRowBackground(Color.card)

                if let suggestion = suggestedScheme {
                    Section {
                        Button {
                            scheme = suggestion
                        } label: {
                            Label("Use “\(suggestion)”", systemImage: "wand.and.stars")
                        }
                    } footer: {
                        Text("We recognize \(name.trimmingCharacters(in: .whitespaces)) — tap to fill its known scheme.")
                    }
                    .listRowBackground(Color.card)
                }

                if !SchemeRegistry.normalize(scheme).isEmpty {
                    Section {
                        Button {
                            if let url = URL(string: SchemeRegistry.normalize(scheme)) {
                                // Testing a scheme is a setup act, not a reach (0035).
                                // RetriggerGuard.stampAny → no reflection ambushes the
                                // user mid-setup; SelfOpen.mark → SilentOpen swallows the
                                // one automation fire this launch provokes, so it can't
                                // mis-link as an open (0044).
                                // TODO(0044): revisit whether "Test return" should run
                                // the *full* reflection loop as a demo.
                                RetriggerGuard.stampAny()
                                SelfOpen.mark()
                                openURL(url)
                            }
                        } label: {
                            Label("Test return", systemImage: "arrow.uturn.left")
                        }
                    } footer: {
                        Text("Opens the app now so you can confirm this scheme works. Come back here after.")
                    }
                    .listRowBackground(Color.card)
                }

                Section {
                    Toggle("Private / sensitive", isOn: $isSensitive)
                } footer: {
                    Text("Sensitive apps are locked with Face ID and are never shared or included in your archetype (0002).")
                }
                .listRowBackground(Color.card)

                if !symbol.isEmpty {
                    Section("Preview") {
                        Label(name.isEmpty ? "App name" : name, systemImage: symbol)
                    }
                    .listRowBackground(Color.card)
                }
            }
            .warmScreen()
            .navigationTitle("Add app")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }.disabled(!isValid)
                }
            }
        }
    }

    /// A name is enough (0031) — the scheme is optional.
    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func save() {
        let target = Target(
            displayName: name.trimmingCharacters(in: .whitespaces),
            urlScheme: SchemeRegistry.normalize(scheme),
            sfSymbol: symbol.isEmpty ? "app.dashed" : symbol,
            isSensitive: isSensitive,
            sortOrder: nextSortOrder
        )
        // 0052 — is this the user's first? The onboarding funnel's key step, and a
        // question only a count can answer. Read before the insert, and the event
        // carries no app name — see AnalyticsEvent.
        let isFirst = nextSortOrder == 0
        ctx.insert(target)
        ctx.saveRecordingFailure()
        if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
        // Hand the target back BEFORE dismissing, so the caller can stage its follow-up
        // (e.g. TrackedAppsView's pendingSetup) ahead of the sheet's onDismiss firing.
        onSaved?(target)
        dismiss()
    }
}
