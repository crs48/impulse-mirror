import SwiftUI

/// Settings hub: the pause, the Studies section, and privacy.
///
/// Launch scope (0066) trimmed the Sites and Safari-extension rows with the
/// web park and the Journal section (the study is the journal's door). The
/// WP9 home swap trimmed "Add a Mirror": in a study-only app (0082) the
/// funnel's picker is the one place an app is chosen.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    // 0035 — the same observable pause source the home screen uses.
    @State private var pause = PauseState.shared
    @State private var showPauseSheet = false
    // One disarm prompt at a time (0054 review, pass 2 residuals): rapid
    // flipping otherwise queues a Face ID prompt per flip.
    @State private var disarmInFlight = false

    var body: some View {
        NavigationStack {
            Form {
                // Two groups, two headers (Ananta, 2026-08-07): what your
                // mirrors do, and who can see them. No footers anywhere on this
                // screen any more: each explanation now lives on the screen its
                // row opens, so the hub is a list of doors.
                Section {
                    // 0083 WP9 — no "Add a Mirror" row: mirrors exist only
                    // inside a study now (0082), and the funnel's picker is
                    // the one place an app is chosen. (Launch scope 0066 had
                    // already taken the Sites and Safari rows with the web
                    // park.)

                    // 0035 — pause interceptions globally; same presets as
                    // the study card's control.
                    if let until = pause.until {
                        Label("Paused \(PausePhrase.describe(until))", systemImage: "zzz")
                        Button("Resume reflections") { pause.resume() }
                    } else {
                        Button {
                            showPauseSheet = true
                        // The entry point keeps the app's name; the sheet it
                        // opens is titled "Pause Reflections" and carries the
                        // what-it-does sentence, so this row does not repeat it.
                        } label: { Label("Pause Impulse Mirror", systemImage: "zzz") }
                        .sheet(isPresented: $showPauseSheet) {
                            PauseOptionsSheet { pause.pause($0) }
                        }
                    }
                } header: {
                    Text("Mirror")
                }

                // 0066 — no Journal section: a mirror shows its own entries,
                // and that is the only way in.

                // 0083 WP9 — the Studies section (what is running, the
                // archive count, browse mode's funnel-data delete door).
                // 0075's gate rules stand exactly: locked devices see a
                // code-entry row here instead, and entitled ones always reach
                // the paid surface, code or no code.
                ProBetaSection()

                // 0052 — the consent screen. Named to match privacy.md, which
                // now points users here by name. 0054 — the flat app lock:
                // one switch instead of per-app sensitivity.
                Section {
                    Toggle(isOn: Binding(
                        get: { AppLock.shared.enabled },
                        set: { on in
                            if on {
                                AppLock.shared.enabled = true
                            } else {
                                // Turning the lock OFF is itself gated (0054
                                // review): otherwise anyone holding the unlocked
                                // phone could disarm it here, no Face ID asked.
                                guard !disarmInFlight else { return }
                                disarmInFlight = true
                                Task {
                                    defer { disarmInFlight = false }
                                    if await BiometricLock.authenticate(reason: "Turn off the app lock") {
                                        AppLock.shared.enabled = false
                                    } else {
                                        // Same-value store on purpose: the
                                        // mutation invalidates the view so the
                                        // switch snaps back to ON after a failed
                                        // or cancelled auth (pass 2).
                                        AppLock.shared.enabled = true
                                    }
                                }
                            }
                        })) {
                        // Says what it locks (Ananta, 2026-08-07): the lock
                        // covers the surfaces that SHOW your words and patterns
                        // (mirrors, journal, weekly review), never the app or
                        // the reflection prompt itself. "Lock with Face ID"
                        // read as locking everything.
                        Label("Require \(BiometricLock.uiName) to view your reflections", systemImage: "faceid")
                    }
                    // A device that cannot authenticate cannot arm the lock —
                    // authenticate() fails open there, which would make the
                    // switch pure decoration (0054 review, pass 2).
                    .disabled(!BiometricLock.isAvailable && !AppLock.shared.enabled)
                    NavigationLink {
                        DiagnosticsView()
                    } label: { Label("Diagnostics & Data", systemImage: "waveform.path.ecg") }
                } header: {
                    Text("Privacy")
                }
                // No footer (Ananta, 2026-08-07): the data-flow disclosure moved
                // to the top of DiagnosticsView, which is the screen it is
                // about. The toggle above now names its own scope, so nothing
                // here is left unexplained.

                // A plain mailto (Ananta, 2026-08-07). Deliberately not the
                // "Report a problem" flow in Diagnostics & Data: that one
                // prefills a diagnostics email to support@ for bugs. This is
                // a line for anything else, and it sends only what the user
                // types. `Link` rather than a Button so a device with no mail
                // client simply does nothing instead of appearing broken.
                Section {
                    Link(destination: URL(string: "mailto:hello@impulsemirror.com")!) {
                        Label("hello@impulsemirror.com", systemImage: "envelope")
                    }
                } header: {
                    Text("Feedback")
                }

                Section {
                    Text("Impulse Mirror · prototype v0")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                // 0075 — the Developer section, Release-visible for the first
                // time, keyed on the beta latch alone (paying does not hand
                // anyone the developer tools). The DEBUG-only screens stay
                // DEBUG-only inside it.
                ProBetaDeveloperSection()
            }
            .utilityGround()   // 0060 phase 4: the ground only; Form/List structure stays
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
