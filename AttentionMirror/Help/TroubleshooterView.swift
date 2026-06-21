import SwiftUI
import SwiftData

/// "It's not working" → self-diagnose, then branch on the symptom to a specific
/// fix (0014). Reuses `AutomationVerification` (did it ever fire?) and a URL-scheme
/// check (can we reopen the app?), with a live test and a GitHub escape hatch.
struct TroubleshooterView: View {
    let target: Target

    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query private var allTargets: [Target]

    @State private var diagnosis: SetupDiagnosis?
    @State private var symptom: Symptom?
    @State private var consent = TelemetryConsent.shared

    enum Symptom: String, CaseIterable, Identifiable {
        case nothing = "Nothing pops up"
        case banner = "A banner asks before it runs"
        case noReturn = "It pops up, but won't send me back"
        case loops = "It keeps popping up in a loop"
        case worksNow = "It's working now!"
        var id: String { rawValue }

        var fix: String {
            switch self {
            case .nothing:
                return "The automation probably isn't set up (or is set to the wrong app or disabled). Re-watch the setup, and make sure you picked \("this app") and chose “Is Opened”."
            case .banner:
                return "“Ask Before Running” is still on. Open the automation in Shortcuts and turn it OFF (or turn on “Run Immediately”)."
            case .noReturn:
                return "We can't reopen the app from “Open”. Check that the app's URL scheme is correct in its settings here."
            case .loops:
                return "Opening the app from the reflection is re-triggering the automation. A short cooldown prevents this — make sure you're on the latest version."
            case .worksNow:
                return "Great — you're all set. Open your apps like normal and your mirror will fill in."
            }
        }
    }

    var body: some View {
        @Bindable var consent = consent
        return List {
            if let d = diagnosis {
                Section("What we can see") {
                    diagnosisRow("Reflection has fired before", d.everFired)
                    diagnosisRow("Can reopen \(target.displayName)", d.canReopen)
                    Text(d.likelyCause(appName: target.displayName))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            Section("When you open \(target.displayName)…") {
                ForEach(Symptom.allCases) { s in
                    Button { symptom = s } label: {
                        HStack {
                            Text(s.rawValue).foregroundStyle(.primary)
                            Spacer()
                            if symptom == s { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                }
                if let symptom {
                    Text(symptom.fix)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }

            Section {
                Button {
                    ReflectionRouter.shared.begin(targetId: target.id, surface: "preview")
                } label: { Label("Test it now (preview)", systemImage: "sparkles") }

                NavigationLink {
                    ScrollView { SetupGuide(appName: target.displayName).padding() }
                        .navigationTitle("Re-watch setup")
                } label: { Label("Re-watch setup", systemImage: "list.number") }

                Button {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                } label: { Label("Open Shortcuts", systemImage: "arrow.up.forward.app") }
            }

            if let summary = CrashDiagnostics.shared.latestSummary {
                Section("On-device diagnostics") {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("A recent crash or hang was detected")
                            Text(summary).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Toggle("Attach it when I report a problem", isOn: $consent.shareCrashDiagnostics)
                }
            }

            Section {
                Button { openIssue() } label: {
                    Label("Still stuck? Report it", systemImage: "ladybug")
                }
            } footer: {
                Text("Opens a prefilled GitHub issue with only your iOS version and a couple of yes/no diagnostics — never the names of the apps you track."
                     + (consent.shareCrashDiagnostics && CrashDiagnostics.shared.latestSummary != nil
                        ? " The crash summary above is included because you opted in." : ""))
            }
        }
        .navigationTitle("Troubleshooting")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { diagnosis = SetupDiagnosis.run(for: target) }
    }

    private func diagnosisRow(_ label: String, _ ok: Bool) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(ok ? .green : .orange)
            Text(label)
        }
    }

    private func openIssue() {
        var report = (diagnosis ?? SetupDiagnosis.run(for: target)).report(targetCount: allTargets.count)
        // Attach the PII-free crash summary only when the user has opted in.
        if TelemetryConsent.shared.shareCrashDiagnostics, let line = CrashDiagnostics.shared.reportLine() {
            report += "\n\(line)"
        }
        guard var comps = URLComponents(string: "https://github.com/crs48/attention-mirror/issues/new") else { return }
        comps.queryItems = [
            .init(name: "title", value: "Setup help"),
            .init(name: "body", value: "What happens: \(symptom?.rawValue ?? "(describe)")\n\n\(report)"),
        ]
        if let url = comps.url { openURL(url) }
    }
}
