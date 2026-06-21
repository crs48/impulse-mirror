import SwiftUI
import SwiftData

/// Research opt-in, surveys, and withdrawal (0008). The blog/backend is out of app
/// scope; this is the consented, on-device data‑contribution surface.
struct ResearchSettingsView: View {
    @Environment(\.modelContext) private var ctx
    @State private var consent = ConsentStore.shared
    @State private var runningSurvey: SurveySpec?
    @Query private var responses: [SurveyResponse]

    var body: some View {
        Form {
            Section {
                Toggle("Contribute to research (surveys)", isOn: $consent.surveysOptIn)
            } header: {
                Text("Opt in")
            } footer: {
                Text("Knowingly-answered surveys only. De-identified, on device, no app names or behavioral logs. Withdraw anytime.")
            }

            if consent.surveysOptIn {
                Section("Available surveys") {
                    ForEach(SurveyCatalog.all) { spec in
                        Button { runningSurvey = spec } label: {
                            VStack(alignment: .leading) {
                                Text(spec.title).foregroundStyle(.primary)
                                Text("\(spec.questions.count) questions").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section {
                Text("You've contributed \(responses.count) response\(responses.count == 1 ? "" : "s").")
                    .font(.footnote).foregroundStyle(.secondary)
                if !responses.isEmpty {
                    Button("Withdraw & delete my responses", role: .destructive) {
                        for r in responses { ctx.delete(r) }
                        try? ctx.save()
                    }
                }
            }
        }
        .navigationTitle("Research")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $runningSurvey) { spec in SurveyRunner(spec: spec) }
    }
}

/// Runs one survey; saves a de-identified response on finish. Always skippable.
struct SurveyRunner: View {
    let spec: SurveySpec
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var answers: [String] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if index == 0 {
                    Text(spec.intro).font(.callout).foregroundStyle(.secondary)
                }
                let q = spec.questions[index]
                Text(q.text).font(.system(.title3, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                ForEach(q.options, id: \.self) { option in
                    Button { choose(option) } label: {
                        Text(option).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button("Skip this one") { choose("(skipped)") }
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(spec.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private func choose(_ option: String) {
        answers.append(option)
        if index + 1 < spec.questions.count {
            index += 1
        } else {
            ctx.insert(SurveyResponse(surveyId: spec.id, answers: answers))  // de-identified
            try? ctx.save()
            dismiss()
        }
    }
}
