import XCTest
@testable import ImpulseMirror

/// StudyLint over rendered reports: the banned vocabulary (ReviewLint's
/// lists plus "toxic" and standalone " should "), the em-dash and slot-leak
/// bans, and the number-or-quote rule with its chrome exemption. Both
/// fixture reports must come out clean.
final class StudyLintTests: XCTestCase {

    private func report(blocks: [StudyReport.Block] = [],
                        chips: [StudyReport.Chip] = [],
                        hiddenNote: String? = nil) -> StudyReport {
        StudyReport(
            schema: 1,
            meta: StudyReport.Meta(packID: "instagram", appName: "Instagram",
                                   weekIndex: 1, dateRange: "Aug 17-23",
                                   hiddenNote: hiddenNote),
            sections: [StudyReport.Section(key: .header, hidden: false,
                                           blocks: blocks,
                                           chips: chips.isEmpty ? nil : chips,
                                           data: nil)])
    }

    private func stat(_ text: String) -> StudyReport.Block {
        StudyReport.Block(templateID: "header.summary", kind: .stat, text: text, slots: nil)
    }

    private func chrome(_ text: String) -> StudyReport.Block {
        StudyReport.Block(templateID: "header.frame", kind: .chrome, text: text, slots: nil)
    }

    // MARK: Banned tokens

    func testBannedTokensAreCaught() {
        for text in ["You should open it 3 times.",
                     "A toxic 7-day pattern.",
                     "That habit is addicting, 12 times.",
                     "Maybe you 3 should pause."] {
            let violations = StudyLint.check(report(blocks: [stat(text)]))
            XCTAssertTrue(violations.contains { $0.rule == "banned token" },
                          "expected a banned-token hit in: \(text)")
        }
    }

    func testShoulderIsNotShould() {
        XCTAssertEqual(StudyLint.check(report(blocks: [
            stat("Looking over your shoulder 3 times."),
        ])), [])
    }

    func testBannedTokensApplyToChromeAndChipsToo() {
        XCTAssertFalse(StudyLint.check(report(blocks: [
            chrome("Great job, keep it up."),
        ])).isEmpty)
        XCTAssertFalse(StudyLint.check(report(chips: [
            StudyReport.Chip(reflectionID: "0", text: "feeling guilty about it", caption: nil),
        ])).isEmpty)
        XCTAssertFalse(StudyLint.check(report(hiddenNote: "3 sections improved."))
            .isEmpty)
    }

    // MARK: Em dash and slot leaks

    func testEmDashIsCaught() {
        let violations = StudyLint.check(report(blocks: [
            stat("22 reaches \u{2014} most of them late."),
        ]))
        XCTAssertTrue(violations.contains { $0.rule == "em dash" })
    }

    func testSlotLeakIsCaught() {
        let violations = StudyLint.check(report(blocks: [
            stat("You reached for {app} 191 times."),
        ]))
        XCTAssertTrue(violations.contains { $0.rule == "slot leak" })
    }

    func testSeparatorAndNewlineAreCaughtInBlocks() {
        XCTAssertTrue(StudyLint.check(report(blocks: [
            stat("191 reaches | 148 reasons"),
        ])).contains { $0.rule == "' | ' separator" })
        XCTAssertTrue(StudyLint.check(report(blocks: [
            stat("191 reaches\n148 reasons"),
        ])).contains { $0.rule == "newline" })
    }

    // MARK: Number-or-quote

    func testStatWithoutNumberOrQuoteFails() {
        let violations = StudyLint.check(report(blocks: [
            stat("The week leaned toward the evening."),
        ]))
        XCTAssertTrue(violations.contains { $0.rule == "stat without number or quote" })
    }

    func testStatWithAQuoteOrANumeralPasses() {
        XCTAssertEqual(StudyLint.check(report(blocks: [
            stat("On day 0 you said \"people, I think\"."),
            stat("\"open it to post, not to compare\""),
            stat("About 27 a day, steady across the week."),
        ])), [])
    }

    func testEmptyQuotePairIsNotAQuote() {
        XCTAssertFalse(StudyLint.check(report(blocks: [
            stat("The week said \"\" about itself."),
        ])).isEmpty)
    }

    func testChromeIsExemptFromNumberOrQuoteOnly() {
        XCTAssertEqual(StudyLint.check(report(blocks: [
            chrome("Nothing in here is a verdict. It's a mirror."),
        ])), [])
    }

    func testChipsCountAsQuotes() {
        XCTAssertEqual(StudyLint.check(report(chips: [
            StudyReport.Chip(reflectionID: "0",
                             text: "no numerals in these words at all",
                             caption: "Fri 10:42 PM \u{00B7} Feeling alone"),
        ])), [])
    }

    // MARK: The rendered fixtures come out clean

    func testBothFixtureReportsPassLint() throws {
        let templates = try StudyTestData.templates()
        for fixture in ["week_instagram_dense.json", "week_claude_sparse.json"] {
            let week = try StudyTestData.week(fixture)
            let violations = StudyLint.check(
                StudyRenderer.render(week: week, templates: templates))
            XCTAssertEqual(violations, [], "\(fixture): \(violations)")
        }
    }
}
