import XCTest
@testable import AttentionMirror

/// The review quality lab's deterministic layer (0040): fixture integrity, the
/// lint, and the template floor. (What CAN'T be tested here — model output
/// quality, blind-rating UX, live cost — is the doc's lab-session work.)
final class ReviewTests: XCTestCase {

    // MARK: - Fixtures

    func testAllFixturesLoad() throws {
        let all = try DigestFixtures.all()
        XCTAssertEqual(all.count, DigestFixtures.names.count)
        XCTAssertEqual(all.count, 9, "eight scenarios, with the steady pair as two files")
    }

    func testFixturesAreInternallyConsistent() throws {
        for (name, digest) in try DigestFixtures.all() {
            XCTAssertEqual(digest.version, 1, name)
            XCTAssertEqual(digest.hourHistogram.count, 24, name)
            XCTAssertFalse(digest.apps.isEmpty, name)
            for app in digest.apps {
                XCTAssertLessThanOrEqual(app.opens, app.reaches, "\(name)/\(app.app)")
                if digest.firstWeek {
                    XCTAssertNil(app.comparison,
                                 "\(name)/\(app.app): a first week has no prior to compare against")
                } else {
                    XCTAssertNotNil(app.comparison,
                                    "\(name)/\(app.app): comparisons are pre-formatted, never model-computed")
                }
                if let h = app.peakHour { XCTAssertTrue((0...23).contains(h), name) }
            }
            if digest.firstWeek {
                XCTAssertNil(digest.lastHeadline, "\(name): no prior review to avoid repeating")
            }
            for finding in digest.findings {
                XCTAssertTrue(finding.sentence.contains(String(finding.n)),
                              "\(name): finding must quote its own evidence n=\(finding.n): \(finding.sentence)")
                XCTAssertFalse(finding.sentence.contains("\u{2014}"),
                               "\(name): findings are user-facing, no em dashes (0035)")
            }
        }
    }

    func testEvidenceFloorSplitsThinWeekFromTheRest() throws {
        for (name, digest) in try DigestFixtures.all() {
            if name == "thin-week" {
                XCTAssertFalse(digest.meetsEvidenceFloor, name)
            } else {
                XCTAssertTrue(digest.meetsEvidenceFloor, name)
            }
        }
    }

    func testSteadyPairSharesShapeButNotHeadlineHistory() throws {
        let week1 = try DigestFixtures.load("steady-week")
        let week2 = try DigestFixtures.load("steady-week-2")
        XCTAssertEqual(week1.apps.map(\.app), week2.apps.map(\.app))
        XCTAssertNotEqual(week1.lastHeadline, week2.lastHeadline,
                          "week 2 carries week 1's plausible review headline as its repetition guard")
    }

    // MARK: - Lint

    private func cleanReview(for digest: WeeklyDigest) -> WeeklyReview {
        WeeklyReview(headline: "A week of \(digest.totalReaches) reaches.",
                     changed: digest.apps.compactMap(\.comparison).map { "\($0)." },
                     steady: [],
                     noticing: digest.findings.first?.sentence ?? "A quiet week.",
                     paragraph: nil)
    }

    func testLintPassesACleanReview() throws {
        let digest = try DigestFixtures.load("big-change")
        let verdict = ReviewLint.check(cleanReview(for: digest), against: digest)
        XCTAssertTrue(verdict.passed, "\(verdict)")
    }

    func testLintCatchesEmDash() throws {
        let digest = try DigestFixtures.load("big-change")
        var review = cleanReview(for: digest)
        review.headline = "A heavy week \u{2014} mostly Instagram."
        XCTAssertTrue(ReviewLint.check(review, against: digest).emDash)
    }

    func testLintCatchesCoachVoice() throws {
        let digest = try DigestFixtures.load("big-change")
        var review = cleanReview(for: digest)
        review.noticing = "Great job, you should consider a goal for next week."
        XCTAssertNotNil(ReviewLint.check(review, against: digest).bannedPhrase)
    }

    func testLintCatchesStrayNumbers() throws {
        let digest = try DigestFixtures.load("big-change")
        var review = cleanReview(for: digest)
        // 25 = 34 - 9: exactly the arithmetic the model is forbidden to do.
        // (The correct total, 43, is in the allowed set; a miscomputation isn't.)
        review.headline = "You reached 25 more times for Instagram than Reddit."
        XCTAssertEqual(ReviewLint.check(review, against: digest).strayNumbers, ["25"])
    }

    func testLintAllowsQuotedTotalsAndTwelveHourClock() throws {
        let digest = try DigestFixtures.load("big-change")
        var review = cleanReview(for: digest)
        // total reaches (43) is a derived value the digest vouches for, and
        // peakHour 22 may legitimately be written as 10pm.
        review.headline = "You reached \(digest.totalReaches) times, most of it after 10pm."
        let verdict = ReviewLint.check(review, against: digest)
        XCTAssertTrue(verdict.passed,
                      "totals and 12-hour peak conversions are legitimate quotes: \(verdict)")
    }

    func testLintCatchesOverlongReview() throws {
        let digest = try DigestFixtures.load("big-change")
        var review = cleanReview(for: digest)
        review.paragraph = Array(repeating: "and on it went", count: 60).joined(separator: " ")
        XCTAssertTrue(ReviewLint.check(review, against: digest).overLong)
    }

    // MARK: - Template floor

    func testTemplateWriterIsDeterministicAndLintClean() async throws {
        for (name, digest) in try DigestFixtures.all() where digest.meetsEvidenceFloor {
            let a = try await TemplateWriter().write(digest)
            let b = try await TemplateWriter().write(digest)
            XCTAssertEqual(a, b, "\(name): the floor is deterministic")
            let verdict = ReviewLint.check(a, against: digest)
            XCTAssertTrue(verdict.passed, "\(name): template must be lint-clean by construction: \(verdict)")
        }
    }

    func testTemplateWriterRefusesAThinWeek() async throws {
        let thin = try DigestFixtures.load("thin-week")
        do {
            _ = try await TemplateWriter().write(thin)
            XCTFail("a below-floor week produces no review at all (0038), not a hedged one")
        } catch ReviewError.belowEvidenceFloor {}
    }

    func testTemplateWriterSkipsComparisonsOnAFirstWeek() async throws {
        let first = try DigestFixtures.load("first-week")
        let review = try await TemplateWriter().write(first)
        XCTAssertTrue(review.changed.isEmpty, "no prior week, nothing changed")
    }

    // MARK: - Wire format

    func testDigestEncodingIsStable() throws {
        let digest = try DigestFixtures.load("big-change")
        let a = try OpenRouterClient.digestEncoder.encode(digest)
        let b = try OpenRouterClient.digestEncoder.encode(digest)
        XCTAssertEqual(a, b, "sorted keys: identical digests must produce identical request bytes")
    }

    func testReviewDecodingToleratesACodeFence() {
        let json = #"{"headline":"h","changed":[],"steady":[],"noticing":"n","paragraph":null}"#
        XCTAssertNotNil(OpenRouterClient.decodeReview(json))
        XCTAssertNotNil(OpenRouterClient.decodeReview("```json\n\(json)\n```"))
    }

    func testPromptsLoadAndForbidTheRightThings() {
        for version in ReviewPrompt.versions {
            let text = ReviewPrompt.text(version: version)
            XCTAssertTrue(text.contains("mirror, not a coach"), version)
            XCTAssertTrue(text.contains("firstWeek"), version)
            XCTAssertTrue(text.contains("No em dashes"), version)
        }
        XCTAssertTrue(ReviewPrompt.text(version: "v2").contains("question"),
                      "v2 is the question-closer variant (0040)")
        let v3 = ReviewPrompt.text(version: "v3")
        XCTAssertTrue(v3.contains("never about the person"),
                      "v3's humor must punch at the situation, not the user")
        XCTAssertTrue(v3.contains("never worth a wrong number"),
                      "v3 keeps grounding senior to comedy")
    }
}
