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
        XCTAssertEqual(all.count, 18,
                       "the structured ten + the freeform family (0049 adds the scattered week) + the saga")
    }

    func testFreeformFixturesModelTheSimplifiedApp() throws {
        for name in ["freeform-week", "freeform-terse-week",
                     "freeform-essay-week", "freeform-scattered-week"] {
            let digest = try DigestFixtures.load(name)
            for app in digest.apps {
                XCTAssertNil(app.topReason,
                             "\(name): the taxonomy is gone; there is no canonical reason to aggregate")
            }
            XCTAssertFalse((digest.reachLog ?? []).isEmpty, name)
            XCTAssertFalse((digest.reflections ?? []).isEmpty, name)
            for block in digest.reflections ?? [] {
                XCTAssertTrue(block.contains("Q: Why are you opening"),
                              "\(name): one question, always the same shape")
            }
        }
        // The essay week is the point: real spoken rambles, not chip taps.
        let essays = try DigestFixtures.load("freeform-essay-week").reflections ?? []
        XCTAssertTrue(essays.contains { $0.count > 800 },
                      "at least one answer must be essay-length, because users will be")
    }

    func testScatteredWeekIsIncoherentInWordsAndExactInNumbers() throws {
        // 0049 — the coherence stress test. The skeleton (counts, log,
        // histogram) is Swift-grade exact; the answers are scattered
        // speech: false starts, dangling antecedents, one that never
        // resolves. If this fixture ever gets tidied up, it stops
        // testing the thing it exists to test.
        let digest = try DigestFixtures.load("freeform-scattered-week")
        let answers = (digest.reflections ?? []).joined(separator: "\n")
        XCTAssertTrue(answers.contains("just seeing if — no. yeah."),
                      "a false start survives verbatim")
        XCTAssertTrue(answers.contains("wait no that was tuesday"),
                      "a self-correcting ramble survives verbatim")
        XCTAssertTrue(answers.contains("nnn. no reason. hand"),
                      "one answer never resolves into sense")
        // And the parts the model may quote as fact stay verifiable.
        XCTAssertTrue(digest.meetsEvidenceFloor)
        XCTAssertEqual(digest.totalReaches, 24)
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
            // 0041 — the qualitative layers stay consistent with the numbers.
            let appNames = Set(digest.apps.map(\.app))
            if let log = digest.reachLog {
                XCTAssertLessThanOrEqual(log.count, digest.totalReaches,
                                         "\(name): the log never claims more reaches than the digest counts")
                for row in log {
                    let cols = row.components(separatedBy: " | ")
                    XCTAssertEqual(cols.count, 5, "\(name): row shape day|time|app|reason|outcome: \(row)")
                    XCTAssertTrue(appNames.contains(cols[2]),
                                  "\(name): log app \(cols[2]) must exist in apps")
                }
            }
        }
    }

    // MARK: - Document rendering (0041)

    func testDocumentRenderingIsDeterministicAndLayered() throws {
        let digest = try DigestFixtures.load("big-change")
        let a = DigestDocument.render(digest)
        XCTAssertEqual(a, DigestDocument.render(digest), "same digest, same bytes")
        XCTAssertTrue(a.contains("## Numbers"), "fenced numeric core")
        XCTAssertTrue(a.contains("## Reach log"))
        XCTAssertTrue(a.contains("## Reflections"))
        XCTAssertFalse(a.contains("\"reachLog\""),
                       "the fenced JSON is numbersOnly; layers render as markdown, not twice")

        var stripped = digest
        stripped.reachLog = nil
        stripped.reflections = nil
        let bare = DigestDocument.render(stripped)
        XCTAssertFalse(bare.contains("## Reach log"))
        XCTAssertFalse(bare.contains("## Reflections"))
    }

    // MARK: - History layer (0042/0046)

    func testHistoryLayerRendersBetweenNumbersAndLog() throws {
        var digest = try DigestFixtures.load("big-change")
        digest.history = ["week of Jul 5 | 55 | 44 | Instagram",
                          "week of Jul 12 | 43 | 31 | Reddit"]
        digest.pastReviews = ["Jul 12: \"Reddit put up a fight this week.\" Noticed: the report keeps starring in your Reddit answers."]
        digest.trendNotes = ["Your reaches have fallen 2 weeks in a row."]
        let doc = DigestDocument.render(digest)

        XCTAssertTrue(doc.contains("## History"))
        XCTAssertTrue(doc.contains("| week of Jul 12 | 43 | 31 | Reddit |"))
        XCTAssertTrue(doc.contains("What your past reviews said:\n- Jul 12:"))
        let numbers = doc.range(of: "## Numbers")!
        let history = doc.range(of: "## History")!
        let log = doc.range(of: "## Reach log")!
        XCTAssertTrue(numbers.lowerBound < history.lowerBound
                      && history.lowerBound < log.lowerBound,
                      "context before detail: Numbers, then History, then the log")
        // Trend notes are digest-grade claims and ride inside the fenced
        // Numbers JSON; the other history layers must not render twice.
        XCTAssertTrue(doc.contains("\"trendNotes\""))
        XCTAssertFalse(doc.contains("\"history\""))
        XCTAssertFalse(doc.contains("\"pastReviews\""))

        // A digest without the layers renders no History section at all.
        XCTAssertFalse(DigestDocument.render(try DigestFixtures.load("big-change"))
            .contains("## History"))
    }

    func testHistoryLayerNumeralsEnterTheAllowedSet() throws {
        var digest = try DigestFixtures.load("big-change")
        digest.history = ["week of Jun 28 | 61 | 48 | Instagram"]
        digest.trendNotes = ["Your quietest week since March: 61 reaches."]
        digest.pastReviews = ["Jul 5: \"A louder week.\" Noticed: 4 reaches after midnight."]
        for numeral in ["61", "48", "28", "5", "4"] {
            XCTAssertTrue(digest.allNumerals.contains(numeral), numeral)
        }
    }

    func testChipOnlyWeekRendersWithoutReflections() throws {
        let digest = try DigestFixtures.load("chip-only-week")
        XCTAssertNil(digest.reflections)
        let doc = DigestDocument.render(digest)
        XCTAssertTrue(doc.contains("## Reach log"))
        XCTAssertFalse(doc.contains("## Reflections"),
                       "a chip-only week carries a log and no transcripts, and that is fine")
    }

    func testLogRowCapAddsLintableRemainder() throws {
        var digest = try DigestFixtures.load("big-change")
        digest.reachLog = (0..<300).map { "Mon | 9:00pm | Instagram | bored | opened (\($0))" }
        let doc = DigestDocument.render(digest)
        XCTAssertTrue(doc.contains("...and 50 more reaches not shown."))
        XCTAssertTrue(digest.allNumerals.contains("50"),
                      "the remainder count must be quotable without tripping the lint")
    }

    func testQualitativeLayerNumeralsEnterTheAllowedSet() throws {
        let digest = try DigestFixtures.load("heavy-week")
        // "41s of deciding" lives only in a log row; "quarterly" thread times only in reflections.
        XCTAssertTrue(digest.allNumerals.contains("41"))
        for row in digest.reachLog ?? [] {
            for numeral in row.numerals {
                XCTAssertTrue(digest.allNumerals.contains(numeral), "log numeral \(numeral)")
            }
        }
        for block in digest.reflections ?? [] {
            for numeral in block.numerals {
                XCTAssertTrue(digest.allNumerals.contains(numeral), "reflection numeral \(numeral)")
            }
        }
    }

    // MARK: - Reflection selection (0041)

    private func thread(app: String, at: Date = Date(), counted: Bool = true,
                        sensitive: Bool = false,
                        userText: String = "honestly avoiding the report") -> ReflectionSelector.Thread {
        .init(appName: app, startedAt: at, isCountedReach: counted, turns: [
            (isUser: false, text: "Why are you opening this?", isSensitive: sensitive, isProbe: false),
            (isUser: true, text: userText, isSensitive: sensitive, isProbe: false),
        ])
    }

    func testSelectorExcludesSensitiveAndUncountedAndChipOnly() {
        let threads = [
            thread(app: "Instagram"),
            thread(app: "Secret", sensitive: true),
            thread(app: "Reddit", counted: false),
            thread(app: "X", userText: "bored"),   // chip-length, not substantive
        ]
        let kept = ReflectionSelector.select(threads)
        XCTAssertEqual(kept.map(\.appName), ["Instagram"],
                       "sensitive turns, uncounted reaches and chip-only sessions never ship")
    }

    func testSelectorCapsSessionsAndPerApp() {
        let many = (0..<20).map {
            thread(app: $0 < 10 ? "Instagram" : "Reddit",
                   at: Date(timeIntervalSince1970: Double($0) * 100),
                   userText: String(repeating: "words ", count: 10 + $0))
        }
        let kept = ReflectionSelector.select(many)
        XCTAssertLessThanOrEqual(kept.count, ReflectionSelector.maxSessions)
        XCTAssertLessThanOrEqual(kept.filter { $0.appName == "Instagram" }.count,
                                 ReflectionSelector.maxPerApp)
        let dates = kept.map(\.startedAt)
        XCTAssertEqual(dates, dates.sorted(), "document order is chronological")
    }

    func testSelectorKeepsEssayAnswersAndTrimsOnlyMarathons() {
        let essay = String(repeating: "and then I kept scrolling ", count: 40)   // ~1,040 chars
        let marathon = String(repeating: "x", count: 3_000)
        var t = thread(app: "Reddit", userText: essay)
        t.turns.append((isUser: true, text: marathon, isSensitive: false, isProbe: false))
        let block = ReflectionSelector.renderBlock(t)
        XCTAssertTrue(block.contains(essay.trimmingCharacters(in: .whitespaces)),
                      "a real spoken essay survives rendering untrimmed")
        XCTAssertFalse(block.contains(marathon),
                       "a marathon is capped at maxAnswerChars")
        XCTAssertTrue(block.contains(String(repeating: "x", count: ReflectionSelector.maxAnswerChars)))
    }

    func testSelectorRenderBlockShape() {
        let block = ReflectionSelector.renderBlock(
            thread(app: "Reddit", at: Date(timeIntervalSince1970: 1_753_200_000)))
        XCTAssertTrue(block.hasPrefix("### Reddit, "))
        XCTAssertTrue(block.contains("Q: Why are you opening this?"))
        XCTAssertTrue(block.contains("A: honestly avoiding the report"))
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
        let v4 = ReviewPrompt.text(version: "v4")
        XCTAssertTrue(v4.contains("never a source for a statistic"),
                      "v4's two-tier rule: counts only from the Numbers block (0041)")
        XCTAssertTrue(v4.contains("quote a short phrase"),
                      "v4 invites verbatim quotes from the week's own words")
        XCTAssertTrue(v4.contains("never about the person"),
                      "v4 keeps v3's safety line")
        let v5 = ReviewPrompt.text(version: "v5")
        XCTAssertTrue(v5.contains("Your real job is the threads"),
                      "v5 makes thematic aggregation the model's job (freeform pivot)")
        XCTAssertTrue(v5.contains("Rough quantifiers are yours"),
                      "v5 allows hedged quantities for themes")
        XCTAssertTrue(v5.contains("verbatim in the Numbers block"),
                      "v5 keeps exact numbers Numbers-block-only")
        XCTAssertTrue(v5.contains("never about the person"),
                      "v5 keeps the safety line")
        let v6 = ReviewPrompt.text(version: "v6")
        XCTAssertTrue(v6.contains("Your real job is the threads"),
                      "v6 keeps the freeform pivot")
        XCTAssertTrue(v6.contains("Write copy for exactly"),
                      "v6 is the wrapped deck (0045): slots come from the Cards block only")
        let v7 = ReviewPrompt.text(version: "v7")
        XCTAssertTrue(v7.contains("Write copy for exactly"),
                      "v7 keeps the deck")
        XCTAssertTrue(v7.contains("say it is still true"),
                      "v7's continuity rule: narrate a held thread, don't rediscover it (0042)")
        XCTAssertTrue(v7.contains("notes, not a style guide"),
                      "v7 guards against self-imitation of past reviews")
        XCTAssertTrue(v7.contains("Never count across rows"),
                      "v7 keeps arithmetic out of the history table")
        let v8 = ReviewPrompt.text(version: "v8")
        XCTAssertTrue(v8.contains("Warmth beats wit"),
                      "v8 is the curator voice (0047)")
        XCTAssertTrue(v8.contains("Two to four short phrases of theirs"),
                      "v8 promotes quotes from garnish to structure")
        XCTAssertTrue(v8.contains("Never write a joke of your own"),
                      "humor may only arrive quoted")
        XCTAssertFalse(v8.contains("roasting"), "the roast retires with v7")
        XCTAssertFalse(v8.contains("irony"), "so does the irony license")
        XCTAssertTrue(v8.contains("Write copy for exactly"),
                      "the deck contract itself is unchanged")
        XCTAssertTrue(v8.contains("say it is still true"),
                      "v8 keeps the continuity rules")
        let v9 = ReviewPrompt.text(version: "v9")
        XCTAssertTrue(v9.contains("Literal beats lyrical"),
                      "v9 bans the lyric register (0048)")
        XCTAssertTrue(v9.contains("structured recap, not prose"),
                      "v9's essay card is declared structure")
        XCTAssertTrue(v9.contains("fourteen words or fewer"),
                      "per-line caps starve the rambling register")
        XCTAssertTrue(v9.contains("Warmth beats wit"),
                      "v9 keeps the curator voice (0047)")
        XCTAssertTrue(v9.contains("Never write a joke of your own"),
                      "and its humor rule")
        XCTAssertTrue(v9.contains("say it is still true"),
                      "and the continuity rules (0046)")
        let v10 = ReviewPrompt.text(version: "v10")
        XCTAssertTrue(v10.contains("Write for a stranger"),
                      "v10 is the stranger test (0049)")
        XCTAssertTrue(v10.contains("Their words can be fragments; yours cannot"),
                      "framing supplies antecedents for quoted fragments")
        XCTAssertTrue(v10.contains("one or two complete sentences"),
                      "the lede slot is complete sentences, always")
        XCTAssertTrue(v10.contains("Never a timeline gesture"),
                      "the exact failure 0049 opened on")
        XCTAssertTrue(v10.contains("Literal beats lyrical"),
                      "v10 keeps 0048's register rules")
        XCTAssertTrue(v10.contains("Warmth beats wit"),
                      "and 0047's curator voice")
        XCTAssertEqual(ReviewPrompt.current, "v10")
    }
}
