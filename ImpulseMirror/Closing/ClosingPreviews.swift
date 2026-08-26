#if DEBUG
import SwiftUI

/// Preview data (0083 WP6 DoD: every screen previewable from fixtures alone,
/// no store). Loads the dense Instagram week and the frozen templates
/// repo-relative via `#filePath` — the `StudyContractsTests` pattern, which
/// is exactly why it works only where the sources do (previews, dev builds)
/// and is fenced to DEBUG.
enum ClosingPreviewData {
    static func repoURL(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)        // ImpulseMirror/Closing/ClosingPreviews.swift
            .deletingLastPathComponent()        // ImpulseMirror/Closing/
            .deletingLastPathComponent()        // ImpulseMirror/
            .deletingLastPathComponent()        // repo root
            .appendingPathComponent(path)
    }

    static var denseWeek: WeekInstance {
        let data = (try? Data(contentsOf: repoURL("Packs/Fixtures/week_instagram_dense.json"))) ?? Data()
        return (try? WeekInstance.decoder().decode(WeekInstance.self, from: data))
            ?? WeekInstance(schema: 1,
                            study: .init(appId: "instagram", appName: "Instagram",
                                         packId: "instagram", family: .socialFeed,
                                         weekIndex: 1, startsOn: "2026-08-17",
                                         endsOn: "2026-08-23"),
                            baseline: nil, reaches: [], clusters: nil,
                            piles: nil, quotes: nil, sort: nil, closing: nil)
    }

    static var templates: StudyTemplates? {
        (try? Data(contentsOf: repoURL("Packs/Templates/templates.json")))
            .flatMap { try? StudyTemplates(data: $0) }
    }

    /// The fixture's context, with the board's Week-2 chips standing in for
    /// door-seeded intention options (doors are WP5/WP8 data at runtime).
    static var context: ClosingContext {
        guard let templates else {
            return ClosingContext(appName: "Instagram", weekIndex: 1,
                                  reasonsCount: 0, units: [], questions: [],
                                  quoteOptions: [], intentionOptions: [])
        }
        return ClosingContext.build(
            week: denseWeek,
            templates: templates,
            intentionOptions: [
                IntentionOption(doorID: .sharperQuestion, label: "Ask \u{201C}avoiding what?\u{201D}"),
                IntentionOption(doorID: .windowHandoff, label: "Plan the laptop-close window"),
                IntentionOption(doorID: .skipMirrorProtection, label: "Let share-opens skip the mirror"),
                IntentionOption(doorID: .noChangeKeepWatching, label: "Change nothing, keep watching"),
            ])
    }

    static var baselineQuestions: [BaselineQuestion] {
        [BaselineQuestion(id: "close_feeling",
                          text: "When you close {app}, how do you usually feel?"),
         BaselineQuestion(id: "hoping_to_find",
                          text: "What do you go there hoping to find: people, escape, inspiration, something else?"),
         BaselineQuestion(id: "one_change",
                          text: "If this week changed one thing about you and {app}, what would you want it to be?")]
    }
}

#Preview("Baseline survey") {
    BaselineSurveyView(questions: ClosingPreviewData.baselineQuestions,
                       appName: "Instagram")
}

#Preview("Closing · intro") {
    ClosingFlowView(context: ClosingPreviewData.context)
}

#Preview("Closing · sorting") {
    ClosingFlowView(context: ClosingPreviewData.context,
                    draft: {
                        var draft = ClosingDraft()
                        draft.step = .sort
                        draft.sortSteps = [SortStep(unitID: "alone", verdict: .same)]
                        return draft
                    }())
}

#Preview("Closing · questions") {
    ClosingFlowView(context: ClosingPreviewData.context,
                    draft: {
                        var draft = ClosingDraft()
                        draft.step = .questions
                        draft.sortSkipped = true
                        return draft
                    }())
}

#Preview("Closing · quote pick") {
    ClosingFlowView(context: ClosingPreviewData.context,
                    draft: {
                        var draft = ClosingDraft()
                        draft.step = .quotePick
                        draft.sortSkipped = true
                        return draft
                    }())
}

#Preview("Closing · intention") {
    ClosingFlowView(context: ClosingPreviewData.context,
                    draft: {
                        var draft = ClosingDraft()
                        draft.step = .intention
                        draft.sortSkipped = true
                        return draft
                    }())
}
#endif
