import SwiftUI

#if DEBUG

/// The report goldens, loaded repo-relative via `#filePath` (the
/// `StudyTestData` convention — no resource plumbing, identical from the
/// app, the previews, and the test host). DEBUG-only, like everything that
/// reads the repo: a device build away from the dev machine has no repo,
/// and the shipping report will be handed a real document by the study
/// pipeline (WP5), never a fixture.
enum ReportGoldens {
    /// Display name → fixture file, the `DigestFixtures.families` shape.
    static let fixtures: [(title: String, file: String)] = [
        ("Instagram, dense sorted week", "report_instagram_dense.golden.json"),
        ("Claude, sparse week", "report_claude_sparse.golden.json"),
    ]

    static func load(_ file: String) throws -> StudyReport {
        let url = URL(fileURLWithPath: #filePath)  // ImpulseMirror/Report/ReportLabView.swift
            .deletingLastPathComponent()            // ImpulseMirror/Report/
            .deletingLastPathComponent()            // ImpulseMirror/
            .deletingLastPathComponent()            // repo root
            .appendingPathComponent("Packs/Fixtures/\(file)")
        return try JSONDecoder().decode(StudyReport.self, from: Data(contentsOf: url))
    }

    /// Previews want a document, not a throw site.
    static func dense() -> StudyReport {
        (try? load("report_instagram_dense.golden.json")) ?? empty
    }

    static func sparse() -> StudyReport {
        (try? load("report_claude_sparse.golden.json")) ?? empty
    }

    private static var empty: StudyReport {
        StudyReport(schema: 1,
                    meta: StudyReport.Meta(packID: "none", appName: "None",
                                           weekIndex: 1, dateRange: "",
                                           hiddenNote: nil),
                    sections: [])
    }
}

/// The Report Lab (0083 WP7): both golden reports, rendered end to end
/// through the real view, reachable from the Developer section without a
/// real study — the retired Review Lab's pattern, and its successor as the
/// only on-device lab. Lives behind the same `#if DEBUG` gate in
/// `ProBetaDeveloperSection`.
struct ReportLabView: View {
    @State private var failure: String?

    var body: some View {
        List {
            Section {
                ForEach(ReportGoldens.fixtures, id: \.file) { fixture in
                    NavigationLink(fixture.title) {
                        golden(fixture.file)
                            .inlineNavigationTitle()
                    }
                }
            } footer: {
                Text("The two frozen goldens from Packs/Fixtures, decoded and "
                     + "rendered through StudyReportView: the report the study "
                     + "pipeline will hand it, without a study.")
            }
        }
        .navigationTitle("Report Lab")
        .utilityGround()
    }

    @ViewBuilder
    private func golden(_ file: String) -> some View {
        switch Result(catching: { try ReportGoldens.load(file) }) {
        case .success(let document):
            StudyReportView(document: document)
        case .failure(let error):
            ContentUnavailableView("Could not load the golden",
                                   systemImage: "doc.questionmark",
                                   description: Text(error.localizedDescription))
        }
    }
}

#endif
