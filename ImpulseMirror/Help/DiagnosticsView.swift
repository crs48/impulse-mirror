import SwiftUI

/// "Diagnostics & Data" (0052) — the first UI `TelemetryConsent` has ever had, and
/// the screen `privacy.md` now points users at by name.
///
/// Two toggles ship. The research one is `#if DEBUG` only (0066: the corpus is
/// parked for launch), and it was never a peer of the other two anyway: its own
/// section, off until asked for, field by field about what it sends, plain about
/// what withdrawal can and cannot do. A pre-ticked Art. 9 box is not consent, and
/// a vague one is not informed.
///
/// Hiding this section is NOT what makes the park safe — consent is persisted, so
/// a hidden switch can still read `true`, and hiding "Stop contributing" would
/// then remove the only way to withdraw. The upload is gated at the sender
/// instead (`ResearchContribution.submitIfConsented`); this section is DEBUG-only
/// so the shipping build offers no opt-in to a feature it would refuse to honour.
struct DiagnosticsView: View {
    @State private var consent = TelemetryConsent.shared
    @State private var ledger = FailureLog.shared
    @State private var runLog = ReviewRunLog.shared
    #if DEBUG
    @State private var showResearchDetail = false
    #endif
    @State private var diagnosticsFile: DiagnosticsFile?
    @State private var retried = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            // The data-flow disclosure, moved off the Settings hub (Ananta,
            // 2026-08-07) so the hub is a list of doors and the explanation
            // lives behind the one it belongs to.
            //
            // The AI-review sentence is the app's ONLY disclosure of that send
            // (the consent-gate question is still open with Chris). It does not
            // leave this screen without a new home. 0086 — but only where the
            // send can happen: on a device the review pipeline never runs for
            // (`isActive` false — every free-launch device), the "one
            // exception" would disclose a feature that does not exist, and be
            // the app's one mention of it.
            Section {
                Text(ProBeta.shared.isActive
                    ? "Everything you log stays on this device unless you export it yourself. One thing is sent for you: when the AI writes your weekly review, that week's reasons go to the AI provider."
                    : "Everything you log stays on this device unless you export it yourself. We never receive it.")
                    .font(.footnote)
            }

            // 0051 — the answer to "where's my weekly review?", in words, before
            // any of the technical rows. This is the question users actually ask.
            // 0075 — but only where the feature exists: on a locked device the
            // status would be the app's one mention of a feature it does not
            // run, so the section goes with it.
            if ProBeta.shared.isActive {
                Section {
                    Text(WeeklyReviewStatus.describe())
                        .font(.footnote)
                    // 0056 — with no template floor, a failed week is genuinely
                    // absent, so the user needs a way to act once the outage is
                    // over. Re-opens the week and clears its backoff; the next
                    // wake does the work.
                    if let week = WeeklyReviewStatus.failedWeek() {
                        Button(retried ? "Will try again shortly" : "Try again") {
                            WeeklyReviewCoordinator.retry(week)
                            retried = true
                        }
                        .disabled(retried)
                    }
                } header: {
                    Text("Last weekly review")
                }
            }

            // 0056 — the receipts. Every wake attempt and what came of it, which
            // is what turns "did anything happen last Sunday?" from a guess into
            // a lookup. Codes and enums only, like the failure ledger below.
            if !runLog.runs.isEmpty {
                Section {
                    ForEach(runLog.runs.prefix(10)) { run in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(run.weekEnding) · \(run.outcome.rawValue) · \(run.source.rawValue)")
                                .font(.footnote.monospaced())
                            Text([run.writer, run.errorCode]
                                    .compactMap { $0 }
                                    .joined(separator: " · "))
                                .font(.caption2).foregroundStyle(.secondary)
                            Text(run.at.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Weekly review attempts")
                } footer: {
                    Text("Which trigger ran, which week it was for, and how it ended. Never what the review said.")
                }
            }

            Section {
                toggle(.operational)
                toggle(.product)
            } header: {
                Text("Helping the app work")
            } footer: {
                Text("Both are on by default and send no identifier and nothing you wrote. Turn either off any time — it takes effect immediately.")
            }

            // Stream 3: its own section, its own explanation, its own
            // consequences. DEBUG only (0066) — the corpus is parked for
            // launch, so the opt-in never reaches a shipping build. The whole
            // flow stays alive here so the parked feature keeps working.
            #if DEBUG
            Section {
                toggle(.research)
                Button("What exactly gets sent?") { showResearchDetail = true }
                    .font(.footnote)
                if consent.isEnabled(.research) {
                    Button("Stop contributing", role: .destructive) {
                        consent.set(.research, false)
                        UsageAnalytics.shared.send(.researchOptedOut)
                    }
                }
            } header: {
                Text("Research")
            } footer: {
                Text("Off unless you turn it on. One anonymous tally a week: which app, which hour, how many reaches. No identifier of any kind, so nothing links it to you or to last week.")
            }
            #endif

            // 0053, relocated here by 0066: this used to live in the research
            // disclosure sheet, which is now DEBUG only. The pilot key ships,
            // so what it is has to be said somewhere a user can read it. The
            // count of requests must match privacy.md's "two requests and
            // nowhere else" — the earlier wording here said one, which was the
            // narrower claim and therefore the wrong one to make.
            // 0086 — gated like the sends it describes: a device the pipeline
            // never runs for (`isActive` false) never asks for a key, so the
            // section would describe requests that are never made.
            if ProBeta.shared.isActive {
                Section {
                    Text("While the app is free to use, it asks our server for a weekly review key using a random ID it made up for itself and keeps in your keychain.")
                        .font(.footnote)
                } header: {
                    Text("About the weekly review key")
                } footer: {
                    Text("That ID goes to two requests and nowhere else: asking for a key, and reporting whether that week's review was written. It is not your name, your email, your Apple ID, or any identifier your device already had.")
                }
            }

            if let summary = CrashDiagnostics.shared.latestSummary {
                Section {
                    Text(summary).font(.footnote.monospaced())
                    if let date = CrashDiagnostics.shared.latestDate {
                        Text("Recorded \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Last crash or hang")
                } footer: {
                    Text("Apple's on-device record. Counts and a version — never a stack trace or anything you logged.")
                }
            }

            if !ledger.records.isEmpty {
                Section {
                    ForEach(ledger.records.prefix(10)) { record in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.code.rawValue).font(.footnote.monospaced())
                            HStack(spacing: 6) {
                                Text(record.at.formatted(date: .abbreviated, time: .shortened))
                                // 0061 — shown to the user, on their own
                                // device, because "a scheme failed" without
                                // naming the app is not something anyone can
                                // act on. It is NOT in the bug report the
                                // button below builds: privacy.md promises a
                                // report never names the apps you track.
                                if let app = record.app {
                                    Text("· \(app.rawValue)").monospaced()
                                }
                            }
                            .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Button("Clear", role: .destructive) { ledger.clear() }
                } header: {
                    Text("Recent internal failures")
                } footer: {
                    Text("A short local list of failure codes, kept so the app can tell you what went wrong. Codes only — never your content. An app name here stays on this device; it is not included when you report a problem.")
                }
            }

            // 0051 — the two egress paths, both user-initiated. Restores the
            // "Report it" button the privacy policy has been describing.
            Section {
                Button {
                    if let url = BugReport.mailURL() { openURL(url) }
                } label: {
                    Label("Report a problem", systemImage: "exclamationmark.bubble")
                }
                // Same consent gate as the report button's automatic section
                // (0054 audit fix) — and the file is built when tapped, not on
                // every render of this screen.
                if consent.isEnabled(.operational) {
                    Button {
                        if let file = LedgerExport.write() {
                            diagnosticsFile = DiagnosticsFile(url: file)
                        }
                    } label: {
                        Label("Share diagnostics file", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Getting help")
            } footer: {
                Text("\u{201C}Report a problem\u{201D} opens a prefilled email to \(BugReport.supportAddress) in your mail app — you read it and send it yourself, from your own address. It goes to us and no one else. Nothing is sent automatically, and neither option ever includes what you wrote in the app.")
            }
        }
        .utilityGround()   // 0060 phase 4: the ground only; Form/List structure stays
        .navigationTitle("Diagnostics & Data")
        .inlineNavigationTitle()
        #if DEBUG
        .sheet(isPresented: $showResearchDetail) { ResearchDisclosureView() }
        #endif
        .sheet(item: $diagnosticsFile, onDismiss: { LedgerExport.cleanup() }) { file in
            ShareLink(item: file.url) {
                Label("Share impulse-mirror-diagnostics.txt", systemImage: "doc.text")
            }
            .padding()
            .compatDetents([.medium])
        }
    }

    private func toggle(_ scope: TelemetryScope) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(scope.title, isOn: Binding(
                get: { consent.isEnabled(scope) },
                set: { on in
                    consent.set(scope, on)
                    if scope == .research {
                        UsageAnalytics.shared.send(on ? .researchOptedIn : .researchOptedOut)
                    }
                }))
            Text(scope.blurb).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct DiagnosticsFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// The full disclosure behind "What exactly gets sent?" — the field-by-field list,
/// so consent is informed rather than gestured at.
///
/// DEBUG only (0066): the corpus is parked for launch and `privacy.md` § 3 now
/// says so instead of describing a payload. If the corpus is un-parked, this view
/// and § 3 go back to mirroring each other field for field — if one changes, both
/// must. The "About the weekly review key" group moved to `DiagnosticsView`,
/// which ships.
#if DEBUG
struct ResearchDisclosureView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Once a week, if you turn this on, the app sends a tally like this — and nothing else:")
                        .font(.subheadline)

                    // The WHOLE tally, shown literally (0054; corrected 0055;
                    // category added 0061): the week, the app's version, the
                    // platform, then app × category × hour × reaches — with the
                    // third row showing the bucketed shape, where the category
                    // IS the whole cell. If a field is added to ResearchPayload
                    // it must appear here too — "that is every field" is a
                    // promise, not a summary.
                    VStack(alignment: .leading, spacing: 4) {
                        Text("week: 2026-W30").font(.footnote.monospaced())
                        Text("app version: 0.1.0").font(.footnote.monospaced())
                        Text("platform: iOS").font(.footnote.monospaced())
                        Text("instagram · social · 23:00 · 8 reaches")
                            .font(.footnote.monospaced())
                        Text("youtube · video · 22:00 · 3 reaches")
                            .font(.footnote.monospaced())
                        Text("dating · 23:00 · 2 reaches")
                            .font(.footnote.monospaced())
                    }
                    .padding(12)
                    .background(Color.platformSecondaryBackground, in: .rect(cornerRadius: 10))

                    Text("That is every field. The app version and platform are there so we can tell iPhone and Mac trends apart and spot a bad release. Each line also names the app's category. For dating and news, the category is the whole line, like the third one above. Nothing about why you reached, how long you deliberated, or whether you went on to open the app is measured or sent.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    group("What it never contains", [
                        "Your own words — typed or spoken reasons, journal entries, transcripts.",
                        "Which dating app, or which news outlet. Those reaches are sent as their category only, so the app itself never leaves your device.",
                        "Any app not on our shipped list — those are reported only as \u{201C}other\u{201D}.",
                        "Any website you track.",
                        "Any identifier: no account, no device ID, no ad ID, no install ID.",
                        "Exact times — only the hour, and only the week, never a timestamp.",
                    ])

                    group("What turning it off does", [
                        "Stops every future contribution, immediately.",
                        "You will not appear in any analysis we run afterward.",
                        "It cannot delete past tallies — we hold no identifier, so there is nothing linking them to you to find. That is what makes them anonymous.",
                    ])

                    group("How we publish", [
                        "Nothing is published unless at least 50 separate weekly contributions land in the same group.",
                        "When too few people have contributed, we say so instead of publishing a thin number.",
                    ])

                    // 0053's "About the weekly review key" group moved to
                    // DiagnosticsView (0066): the pilot key ships and this
                    // sheet does not, so the disclosure had to outlive it.
                }
                .padding()
            }
            .navigationTitle("The Weekly Tally")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func group(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .top, spacing: 6) {
                    Text("\u{2022}")
                    Text(line)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }
}
#endif
