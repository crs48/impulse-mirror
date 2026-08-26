import SwiftUI

/// The browse home's sample report (0082: the dense week, SAMPLE-stickered)
/// — the paywall peek's full-length sibling, and most of App Review's
/// reviewable surface on a device with no study.
///
/// Rendered LIVE from the bundled dense fixture through the real renderer
/// and the real report view, not from a frozen report JSON: the fixtures
/// ship in Release deliberately (project.yml — they are the demo study's
/// narrative, gate D4), so this is the same one-code-path story the demo
/// study uses, and a template change can never strand a stale sample.
struct SampleReportView: View {
    @State private var document: StudyReport?
    @State private var failed = false

    var body: some View {
        Group {
            if let document {
                StudyReportView(document: document)
            } else if failed {
                ContentUnavailableView("The sample couldn't load",
                                       systemImage: "doc.questionmark")
                    .background(Tokens.surface.ignoresSafeArea())
            } else {
                Tokens.surface.ignoresSafeArea()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { sampleBanner }
        .navigationTitle("Sample Report")
        .inlineNavigationTitle()
        .task { render() }
    }

    /// The SAMPLE treatment: one unmissable band, not a diagonal stamp —
    /// the report below stays readable, and the band says whose week this
    /// is not.
    private var sampleBanner: some View {
        HStack(spacing: Tokens.Space.s) {
            Text("SAMPLE")
                .font(.amCaption.weight(.bold))
                .kerning(1.4)
                .foregroundStyle(Tokens.onChip)
                .padding(.horizontal, Tokens.Space.s)
                .padding(.vertical, 3)
                .background(Capsule().fill(Tokens.chip))
                .overlay(Capsule().strokeBorder(Tokens.outlineOnChip,
                                                lineWidth: Tokens.outlineWidth))
            Text("A made-up week, so you can see what a report holds.")
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.gutter)
        .padding(.vertical, Tokens.Space.s)
        .background(Tokens.surface)
        .overlay(alignment: .bottom) {
            Tokens.divider.frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sample report. A made-up week, so you can see what a report holds.")
    }

    private func render() {
        guard document == nil else { return }
        guard let packs = StudyPackLibrary.bundled,
              let week = try? packs.fixtureWeek("week_instagram_dense.json"),
              let templates = try? packs.templates()
        else {
            failed = true
            return
        }
        let pack = try? packs.resolvePack(id: week.study.packId,
                                          appName: week.study.appName)
        document = StudyRenderer.render(week: week, templates: templates,
                                        sharperQuestions: pack?.sharperQuestions ?? [:])
    }
}
