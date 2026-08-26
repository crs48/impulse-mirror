import XCTest
@testable import ImpulseMirror

/// Every user-facing string WP6 ships, walked through the lint vocabulary
/// (0083 WP6: banned tokens, no em dashes, no " | ", no slot leaks). The
/// check mirrors `StudyLint.check`'s common scan — same token list
/// (`ReviewLint.bannedPhrases` ∪ `shameVocabulary` ∪ StudyLint's additions),
/// same padded-substring matching — so the copy registries cannot drift
/// from what the report lint would refuse.
final class SurveyClosingCopyLintTests: XCTestCase {

    private var allStrings: [(location: String, text: String)] {
        SurveyCopy.all.enumerated().map { ("SurveyCopy[\($0.offset)]", $0.element) }
            + ClosingCopy.all.enumerated().map { ("ClosingCopy[\($0.offset)]", $0.element) }
    }

    func testNoBannedTokens() {
        for (location, text) in allStrings {
            let padded = " \(text.lowercased()) "
            for token in StudyLint.bannedTokens where padded.contains(token) {
                XCTFail("\(location) carries banned token \"\(token.trimmingCharacters(in: .whitespaces))\": \(text)")
            }
        }
    }

    func testNoEmDashes() {
        for (location, text) in allStrings {
            XCTAssertFalse(text.contains(ReviewLint.emDash),
                           "\(location) carries an em dash: \(text)")
        }
    }

    func testNoPipeSeparatorsOrSlotLeaks() {
        for (location, text) in allStrings {
            XCTAssertFalse(text.contains(" | "),
                           "\(location) carries a ' | ' separator: \(text)")
            XCTAssertFalse(text.contains("{"),
                           "\(location) leaks a slot: \(text)")
        }
    }

    /// The boards' framing line ships de-fanged (2a says "shame"; the lint
    /// wins over the board — the Wave 1 retro precedent). Pinned so nobody
    /// "restores" the original in a copy pass.
    func testFrameLineKeepsTheAimWithoutTheBannedWord() {
        XCTAssertTrue(ClosingCopy.introFrameLine.contains("aim"))
        XCTAssertFalse(ClosingCopy.introFrameLine.lowercased().contains("shame"))
    }

    /// A pack question's `{app}` slot can never reach the screen: resolution
    /// fills it, and the registries carry no braces at all.
    func testBaselineQuestionResolutionFillsTheAppSlot() {
        let question = BaselineQuestion(id: "close_feeling",
                                        text: "When you close {app}, how do you usually feel?")
        let resolved = question.resolvedText(appName: "Instagram")
        XCTAssertEqual(resolved, "When you close Instagram, how do you usually feel?")
        XCTAssertFalse(resolved.contains("{"))
    }
}
