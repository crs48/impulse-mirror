import SwiftUI

/// "Diagnostics & Data" (0052) — the first UI `TelemetryConsent` has ever had, and
/// the screen `privacy.md` now points users at by name.
///
/// Three toggles, in ascending order of sensitivity. The research one is
/// deliberately **not** a peer of the other two: it sits in its own section, is off
/// until asked for, states what it sends field by field, and says plainly what
/// withdrawal can and cannot do. A pre-ticked Art. 9 box is not consent, and a
/// vague one is not informed.
struct DiagnosticsView: View {
    @State private var consent = TelemetryConsent.shared
    @State private var ledger = FailureLog.shared
    @State private var showResearchDetail = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            // 0051 — the answer to "where's my weekly review?", in words, before
            // any of the technical rows. This is the question users actually ask.
            Section {
                Text(WeeklyReviewStatus.describe())
                    .font(.footnote)
            } header: {
                sectionHeader("Last weekly review")
            }
            .listRowBackground(Color.card)

            Section {
                toggle(.operational)
                toggle(.product)
            } header: {
                sectionHeader("Helping the app work")
            } footer: {
                Text("Both are on by default and send no identifier and nothing you wrote. Turn either off any time — it takes effect immediately.")
            }
            .listRowBackground(Color.card)

            // Stream 3: its own section, its own explanation, its own consequences.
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
                sectionHeader("Research")
            } footer: {
                Text("Off unless you turn it on. One anonymous tally a week: which app, which hour, how many reaches. No identifier of any kind, so nothing links it to you or to last week.")
            }
            .listRowBackground(Color.card)

            if let summary = CrashDiagnostics.shared.latestSummary {
                Section {
                    Text(summary).font(.footnote.monospaced())
                    if let date = CrashDiagnostics.shared.latestDate {
                        Text("Recorded \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    sectionHeader("Last crash or hang")
                } footer: {
                    Text("Apple's on-device record. Counts and a version — never a stack trace or anything you logged.")
                }
                .listRowBackground(Color.card)
            }

            if !ledger.records.isEmpty {
                Section {
                    ForEach(ledger.records.prefix(10)) { record in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.code.rawValue).font(.footnote.monospaced())
                            Text(record.at.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Button("Clear", role: .destructive) { ledger.clear() }
                } header: {
                    sectionHeader("Recent internal failures")
                } footer: {
                    Text("A short local list of failure codes, kept so the app can tell you what went wrong. Codes only — never your content.")
                }
                .listRowBackground(Color.card)
            }

            // 0051 — the two egress paths, both user-initiated. Restores the
            // "Report it" button the privacy policy has been describing.
            Section {
                Button {
                    if let url = BugReport.issueURL() { openURL(url) }
                } label: {
                    Label("Report a problem", systemImage: "exclamationmark.bubble")
                }
                if let file = LedgerExport.write() {
                    ShareLink(item: file) {
                        Label("Share diagnostics file", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                sectionHeader("Getting help")
            } footer: {
                Text("\u{201C}Report a problem\u{201D} opens a prefilled GitHub issue in your browser — you read it and send it yourself. What you type there is visible to us, and would become public if the repository is ever opened up. Nothing is sent automatically, and neither option ever includes what you wrote in the app.")
            }
            .listRowBackground(Color.card)
        }
        .warmScreen()
        .navigationTitle("Diagnostics & Data")
        .inlineNavigationTitle()
        .sheet(isPresented: $showResearchDetail) { ResearchDisclosureView() }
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

/// The full disclosure behind "What exactly gets sent?" — the field-by-field list,
/// so consent is informed rather than gestured at. Mirrors `privacy.md` § 3; if one
/// changes, both must.
struct ResearchDisclosureView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Once a week, if you turn this on, the app sends a tally like this — and nothing else:")
                        .font(.subheadline)

                    // Post-0045 no reason or decision speed is measured. The wire
                    // format still has those slots (sent as "none" and a constant
                    // placeholder), so the caption under the example says so; the
                    // example itself shows the parts that describe the user.
                    VStack(alignment: .leading, spacing: 4) {
                        Text("week: 2026-W30").font(.footnote.monospaced())
                        Text("instagram · 23:00 · 8 reaches, 6 opened")
                            .font(.footnote.monospaced())
                        Text("youtube · 22:00 · 3 reaches, 3 opened")
                            .font(.footnote.monospaced())
                    }
                    .padding(12)
                    .background(Color.sand, in: .rect(cornerRadius: Radius.chip))

                    Text("The tally format also has a reason slot and a decision-speed slot. Neither is measured: reason is sent as \u{201C}none\u{201D} and decision speed as a fixed value that is the same for everyone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    group("What it never contains", [
                        "Your own words — typed or spoken reasons, journal entries, transcripts.",
                        "Any app not on our shipped list — those are reported only as \u{201C}other\u{201D}.",
                        "Anything you marked sensitive, and any website you track.",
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
                }
                .padding()
            }
            .background(Color.canvas.ignoresSafeArea())
            .navigationTitle("The weekly tally")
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
