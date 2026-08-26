import Foundation

/// Every user-facing string the closing flow ships, in one place so
/// `SurveyClosingCopyLintTests` walks the lot through the banned-token check
/// (0083 WP6). Composed strings appear in `all` with representative fills.
///
/// Deviations from boards 2a-2d/1b, all lint-driven (the Wave 1 retro
/// precedent — the lint wins over the board's wording):
/// - 2a's "Wanting less of something isn't shame. It's aim." carries the
///   banned token "shame"; shipped as "isn't a verdict" — same release,
///   same landing.
/// - Every em dash on the boards becomes a period or colon.
enum ClosingCopy {
    // Intro (board 2a).
    static func closingEyebrow(weekIndex: Int) -> String { "WEEK \(weekIndex) · CLOSING" }
    static func introTitle(reasons: Int) -> String { "\(reasons) reasons. Zero judgment." }
    static func introBody(reasons: Int, piles: Int) -> String {
        "Everything you said this week, stacked into \(piles) piles. Read each one, every entry, then tap more, less, or same. Undo anytime."
    }
    static let introFrameLine = "Wanting less of something isn't a verdict. It's aim."
    static func sampleCaption(count: Int) -> String { "said by you, \(count) times" }
    static func pileCount(_ count: Int) -> String { "×\(count)" }
    static let startSorting = "Start Sorting"
    static let skip = "Skip"

    // Sort (boards 2b/2c).
    static func sortProgress(index: Int, total: Int) -> String { "Sorting · pile \(index) of \(total)" }
    static let pause = "Pause"
    static func pileSubtitle(count: Int) -> String { "all \(count), in your words · scroll through them" }
    static let less = "Less"
    static let same = "Same"
    static let more = "More"
    static let undo = "Undo"
    static let undoLast = "Undo last verdict"
    static func toast(name: String, verdict: String) -> String { "\(name) → \(verdict)" }

    // Summary of the sort inside the flow is the report's job; the sort ends
    // straight into the questions (design order, 0081).

    // Questions (board 1b).
    static let questionsTitle = "Before your report"
    static let questionsSubtitle = "The mirror read your week. It noticed things it can't explain. Only you can."
    static func questionProgress(index: Int, total: Int) -> String { "Question \(index) of \(total)" }
    static let skipQuestion = "Skip this question"
    static let continueTitle = "Continue"

    // Quote pick (gate D3).
    static let quotePickTitle = "Your words, up front"
    static let quotePickSubtitle = "Your report's card leads with one line you wrote this week. Pick the one that gets to say it."
    static let quotePickSkipNote = "Skip it and the card sticks to the numbers."

    // Intention (board 3a's Week 2 card).
    static let intentionTitle = "Carry one intention, or none"
    static let intentionSubtitle = "Seeded from your sort. Edit it, write your own, or carry nothing."
    static let intentionPlaceholder = "In your own words"
    static let finish = "Finish & Build My Report"
    static let intentionFootnote = "The mirror will hold you to nothing."

    /// The lint walk.
    static var all: [String] {
        [closingEyebrow(weekIndex: 1),
         introTitle(reasons: 148),
         introBody(reasons: 148, piles: 9),
         introFrameLine,
         sampleCaption(count: 22), pileCount(22),
         startSorting, skip,
         sortProgress(index: 7, total: 23), pause,
         pileSubtitle(count: 28),
         less, same, more, undo, undoLast,
         toast(name: "Avoiding something", verdict: less),
         questionsTitle, questionsSubtitle,
         questionProgress(index: 1, total: 3),
         skipQuestion, continueTitle,
         quotePickTitle, quotePickSubtitle, quotePickSkipNote,
         intentionTitle, intentionSubtitle, intentionPlaceholder,
         finish, intentionFootnote]
    }
}
