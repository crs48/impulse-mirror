import SwiftUI

/// Settings hub: the tracked-apps screen, the pause, and privacy.
///
/// Launch scope (0066) trimmed it to those: the Sites and Safari-extension rows
/// went with the web park, and the Journal section went so that each mirror is
/// the only door to its own entries.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    // 0035 — the same observable pause source the home screen uses.
    @State private var pause = PauseState.shared
    @State private var cooldown = ScreenCooldownState.shared   // 0094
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
                    // Launch scope (0066): the Sites and Safari-extension rows
                    // are gone with the web park. Apps are the whole surface.
                    // No footer: "keeps your history" is said where removal
                    // actually happens (`RemoveMirrorSheet`, the drawer every
                    // remove button opens).
                    NavigationLink {
                        TrackedAppsView()
                    } label: { Label("Add a Mirror", systemImage: "square.grid.2x2") }

                    // 0090 — every mirror and how it asks, in one list.
                    NavigationLink {
                        MirrorStylesView()
                    // A half-filled circle: a degree, which is the axis the
                    // three styles sit on (Ananta, 2026-09-07). Reached after
                    // slider.horizontal.3 read as filters and dial.medium said
                    // "a level" without saying of what.
                    } label: { Label("Mirror styles", systemImage: "circle.lefthalf.filled") }

                    // 0094 — how often the reflection screen may open. Shows
                    // the length, so a mirror that has gone quiet is
                    // explained from here without opening anything.
                    NavigationLink {
                        CooldownView()
                    } label: {
                        LabeledContent {
                            Text(CooldownPhrase.label(cooldown.general))
                        } label: {
                            Label(CooldownPhrase.title, systemImage: "clock")
                        }
                    }

                    // 0035 — pause interceptions globally; same presets as the
                    // home toolbar.
                    if let until = pause.until {
                        Label("Paused \(PausePhrase.describe(until))", systemImage: "zzz")
                        Button("Resume reflections") { pause.resume() }
                    } else {
                        Button {
                            showPauseSheet = true
                        // The entry point keeps the app's name; the sheet it
                        // opens is titled "Pause Reflections" and carries the
                        // what-it-does sentence, so this row does not repeat it.
                        // 0090 — "Pause all reflections", not "Pause Impulse
                        // Mirror": what pauses is the asking, and with three
                        // styles in play that distinction is the mental model
                        // the whole feature rests on. "All" because this is
                        // the global scope; the per-app row names its app.
                        } label: { Label("Pause all reflections", systemImage: "zzz") }
                        .sheet(isPresented: $showPauseSheet) {
                            PauseOptionsSheet { pause.pause($0) }
                        }
                    }
                } header: {
                    Text("Mirrors")
                }

                // 0066 — no Journal section: a mirror shows its own entries,
                // and that is the only way in.

                // 0075 — the Pro beta door: a locked device that is offered
                // the beta sees a code-entry row here, and nothing otherwise.
                // (Until 2026-09-16 an unlocked device saw the subscription
                // section here; payments were removed from the app that day.)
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
                        // (mirrors, overview, journal, weekly review), never the app or
                        // the reflection prompt itself. "Lock with Face ID"
                        // read as locking everything.
                        Label("Require \(BiometricLock.uiName) to view your reflections", systemImage: "faceid")
                    }
                    // A device that cannot authenticate cannot arm the lock —
                    // authenticate() fails open there, which would make the
                    // switch pure decoration (0054 review, pass 2).
                    .disabled(!BiometricLock.isAvailable && !AppLock.shared.enabled)
                    // 0086 — your data is yours: the export moved here from
                    // the Developer group, always visible. The app lock still
                    // gates the tap (the JSON holds every reflection in full).
                    ExportReflectionsRow()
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
                // time, keyed on the beta latch. The DEBUG-only screens stay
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
