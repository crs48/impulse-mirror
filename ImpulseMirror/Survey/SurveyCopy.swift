import Foundation

/// Every user-facing string the baseline survey ships, in one place so
/// `SurveyClosingCopyLintTests` can walk the lot through the banned-token
/// check (0083 WP6: lint vocabulary, no em dashes, no " | ").
///
/// Deviations from the boards are deliberate and lint-driven (the Wave 1
/// retro precedent — the lint wins over the board's punctuation): 1f's
/// em-dashed subtitle becomes two sentences.
enum SurveyCopy {
    static let baselineEyebrow = "BASELINE"
    static let baselineTitle = "Before the mirror goes up"
    static func baselineSubtitle(appName: String) -> String {
        "Three questions about you and \(appName). No right answers. Your report will read the week against this."
    }
    static let later = "Later"
    static let continueTitle = "Continue"
    static let doneTitle = "Done"
    static let speakOrType = "Speak or type"
    static let answerPlaceholder = "In your own words"
    static let transcribing = "Transcribing…"
    static let nothingHeard = "Nothing came through. Hold the mic and speak, or type."

    /// The lint walk. Composed strings appear with representative fills.
    static var all: [String] {
        [baselineEyebrow, baselineTitle,
         baselineSubtitle(appName: "Instagram"),
         later, continueTitle, doneTitle, speakOrType, answerPlaceholder,
         transcribing, nothingHeard]
    }
}
