import XCTest
@testable import ImpulseMirror

/// The renderer's invariants (0078 diff invariant + 0081 mapping table +
/// the WP3 hidden rules): fifteen keys exactly once in canonical order,
/// identical template-id sequences across weeks modulo hidden, hide-on-empty
/// per rule, slot-or-die, and `unclassified` never in a sentence.
final class StudyRendererTests: XCTestCase {

    private var templates: StudyTemplates!
    private var dense: WeekInstance!
    private var sparse: WeekInstance!

    override func setUpWithError() throws {
        templates = try StudyTestData.templates()
        dense = try StudyTestData.week("week_instagram_dense.json")
        sparse = try StudyTestData.week("week_claude_sparse.json")
    }

    private func render(_ week: WeekInstance) -> StudyReport {
        StudyRenderer.render(week: week, templates: templates)
    }

    private func section(_ report: StudyReport, _ key: SectionKey) -> StudyReport.Section {
        report.sections.first { $0.key == key }!
    }

    private func visibleKeys(_ report: StudyReport) -> [SectionKey] {
        report.sections.filter { !$0.hidden }.map(\.key)
    }

    // MARK: The skeleton

    func testEveryCanonicalKeyExactlyOnceInOrder() {
        for week in [dense!, sparse!] {
            XCTAssertEqual(render(week).sections.map(\.key), SectionKey.canonicalOrder)
        }
    }

    func testSkeletonDiff_BothFixturesShareTemplateSequencesModuloHidden() {
        let a = render(dense), b = render(sparse)
        XCTAssertEqual(a.sections.map(\.key), b.sections.map(\.key))
        for (sa, sb) in zip(a.sections, b.sections) where !sa.hidden && !sb.hidden {
            XCTAssertEqual((sa.blocks ?? []).map(\.templateID),
                           (sb.blocks ?? []).map(\.templateID),
                           "section \(sa.key.rawValue) diverged in structure, not just slots")
        }
        // And the slot VALUES do differ — it is the same instrument, not
        // the same report.
        XCTAssertNotEqual(section(a, .header).blocks, section(b, .header).blocks)
    }

    func testDenseVisibility() {
        XCTAssertEqual(visibleKeys(render(dense)),
                       [.header, .sortSummary, .counts, .rhythm, .reasons, .quotes,
                        .answersEcho, .anomalies, .doors, .shareCard, .intention,
                        .fullRecord, .footer])
    }

    func testSparseVisibility_ExactlyTheGuaranteedSections() {
        XCTAssertEqual(visibleKeys(render(sparse)),
                       [.header, .counts, .reasons, .answersEcho, .intention, .footer])
    }

    func testHiddenSectionsCarryNothing() {
        for report in [render(dense), render(sparse)] {
            for section in report.sections where section.hidden {
                XCTAssertNil(section.blocks)
                XCTAssertNil(section.chips)
                XCTAssertNil(section.data)
            }
        }
    }

    func testHiddenNoteCountsHiddenSections() {
        XCTAssertEqual(render(dense).meta.hiddenNote,
                       "2 sections not shown. Nothing to report.")
        XCTAssertEqual(render(sparse).meta.hiddenNote,
                       "9 sections not shown. Nothing to report.")
    }

    // MARK: Hide-on-empty, rule by rule

    func testRhythmHidesBelowFortyReaches() {
        XCTAssertFalse(section(render(dense), .rhythm).hidden)     // 191
        XCTAssertTrue(section(render(sparse), .rhythm).hidden)     // 26
    }

    func testSortGatedSectionsNeedASort() {
        var week = dense!
        week.sort = nil
        let report = render(week)
        XCTAssertTrue(section(report, .sortSummary).hidden)
        XCTAssertTrue(section(report, .doors).hidden)
        XCTAssertTrue(section(report, .fullRecord).hidden)
    }

    func testAnswersEchoNeedsABaseline() {
        var week = dense!
        week.baseline = nil
        XCTAssertTrue(section(render(week), .answersEcho).hidden)
        XCTAssertFalse(section(render(dense), .answersEcho).hidden)
    }

    func testAnomaliesNeedAnsweredQuestions() {
        var week = dense!
        week.closing?.anomalyAnswers = nil
        XCTAssertTrue(section(render(week), .anomalies).hidden)
        XCTAssertFalse(section(render(dense), .anomalies).hidden)
    }

    func testQuotesAndShareCardNeedTheUsersPick() {
        var week = dense!
        week.closing?.shareCardQuoteId = nil
        let report = render(week)
        XCTAssertTrue(section(report, .quotes).hidden,
                      "the desk's unpicked list alone surfaces no quotes section")
        XCTAssertTrue(section(report, .shareCard).hidden)
    }

    func testSharePickOutsideTopIsNoPick() {
        var week = dense!
        let outsideTop = week.reaches.first {
            $0.reflection != nil && week.quotes?.top?.contains($0.id) == false
        }!
        week.closing?.shareCardQuoteId = outsideTop.id
        XCTAssertTrue(section(render(week), .shareCard).hidden)
    }

    func testIntentionNeedsAClosingIntention() {
        var week = sparse!
        week.closing?.intention = nil
        XCTAssertTrue(section(render(week), .intention).hidden)
    }

    func testDeltaAndArchiveAreHiddenStubs() {
        var week = dense!
        week.study.weekIndex = 3
        let report = render(week)
        XCTAssertTrue(section(report, .delta).hidden, "stub hidden in v1, week 2+ included")
        XCTAssertTrue(section(report, .archive).hidden)
    }

    // MARK: The sentences (design numbers, pinned)

    func testDenseHeadline() {
        let blocks = section(render(dense), .header).blocks!
        XCTAssertEqual(blocks.map(\.templateID), ["header.summary", "header.frame"])
        XCTAssertEqual(blocks[0].text,
                       "You reached for Instagram 191 times. You paused to say why 148 times.")
        XCTAssertEqual(blocks[1].text, "Nothing in here is a verdict. It's a mirror.")
    }

    func testDenseCountsCalloutNamesTheHikingTuesday() {
        let blocks = section(render(dense), .counts).blocks!
        XCTAssertEqual(blocks.map(\.templateID), ["counts.callout"])
        XCTAssertEqual(blocks[0].text, "About 27 a day, except Tuesday, which had 9.")
    }

    func testDenseSkipsLine() {
        let text = section(render(dense), .reasons).blocks!
            .first { $0.templateID == "reasons.skips" }!.text
        XCTAssertEqual(text, "43 more reaches went unrecorded. You skipped straight through.")
    }

    func testDenseSortSummary() {
        let blocks = section(render(dense), .sortSummary).blocks!
        XCTAssertEqual(blocks[0].text, "122 reasons, sorted by you.")
        XCTAssertEqual(blocks[1].text,
                       "You asked for less of 80 of your 122 sorted reasons. Not a grade. A map.")
    }

    func testDenseMirrorLineIsTheAloneLateLink() {
        let blocks = section(render(dense), .anomalies).blocks!
        XCTAssertEqual(blocks[0].templateID, "mirror_line.hour_link")
        XCTAssertEqual(blocks[0].text,
                       "34 of your 34 \"Feeling alone\" entries were written after 10 PM.")
        // The mirror line voices the hour link, so the observed list holds
        // the other firing only — no near-duplicate sentence.
        XCTAssertEqual(blocks.dropFirst().map(\.templateID),
                       ["anomalies.observed.quiet_day"])
    }

    func testDenseTensionLine() {
        let blocks = section(render(dense), .answersEcho).blocks!
        XCTAssertEqual(blocks.map(\.templateID), ["answers_echo.tension"])
        XCTAssertEqual(blocks[0].text,
                       "On day 0 you said \"people, I think. or proof I'm not the only one standing still\". This week the log leaned Filling a gap / a wait.")
    }

    func testDenseDoors() {
        let blocks = section(render(dense), .doors).blocks!
        XCTAssertEqual(blocks.map(\.templateID),
                       ["doors.provenance", "doors.window_handoff",
                        "doors.skip_mirror_protection"])
        // blank lives entirely in the evening band; gap and avoid have no
        // band link and the sharper-question door has no {sharper} source,
        // so slot-or-die omits them (flagged as a contract gap).
        XCTAssertEqual(blocks[1].text,
                       "If the 5 PM to 10 PM window went elsewhere, your week would look 29 percent quieter.")
        XCTAssertEqual(blocks[2].text,
                       "Your \"Wanting to share\" reaches end well. Next week the mirror steps aside for them, all 12.")
    }

    func testDenseShareCard() throws {
        let card = section(render(dense), .shareCard)
        XCTAssertEqual(card.blocks?.first?.text,
                       "\"I FINISHED THE MARATHON SIGNUP. I need to tell literally anyone. r/running, you're up.\"")
        XCTAssertEqual(card.blocks?.last?.text, "Week 1 with Instagram.")
        XCTAssertEqual(card.data, .object(["share_stats": .object([
            "reaches": .int(191),
            "peak_hour": .string("10 PM"),
            "skip_rate_pct": .int(23),
            "thread_count": .int(6),
        ])]))
    }

    func testDenseQuoteChips() {
        let chips = section(render(dense), .quotes).chips!
        XCTAssertEqual(chips.count, 3)
        XCTAssertEqual(chips[0].caption, "Fri 10:42 PM \u{00B7} Feeling alone")
        XCTAssertEqual(chips[1].caption, "Fri 10:06 AM \u{00B7} Wanting to share")
        XCTAssertEqual(chips[2].caption, "Mon 3:33 PM \u{00B7} Filling a gap / a wait")
        XCTAssertEqual(chips[2].text,
                       "third time this hour. the post I'm waiting for does not exist.")
    }

    func testSparseTensionQuotesTheHopeAnswer() {
        let blocks = section(render(sparse), .answersEcho).blocks!
        XCTAssertEqual(blocks[0].text,
                       "On day 0 you said \"whether the stalling is actually work\". This week the log leaned Unblocking work.")
    }

    func testFooterCarriesTheDateRange() {
        XCTAssertEqual(section(render(dense), .footer).blocks?.first?.text,
                       "Generated from your reflections, Aug 17-23. Yours to keep, share, or delete.")
    }

    // MARK: Full record

    func testFullRecordGroupsByClusterWithPileNames() throws {
        let data = try XCTUnwrap(section(render(dense), .fullRecord).data)
        guard case .object(let root) = data,
              case .array(let groups)? = root["record_groups"] else {
            return XCTFail("record_groups missing")
        }
        XCTAssertEqual(groups.count, 6)
        // Ordered by count desc: gap 41, alone 34, avoid 28, check 22,
        // share 12, blank 11.
        func field(_ v: JSONValue, _ key: String) -> JSONValue? {
            guard case .object(let o) = v else { return nil }
            return o[key]
        }
        XCTAssertEqual(field(groups[0], "cluster_id"), .string("gap"))
        XCTAssertEqual(field(groups[0], "count"), .int(41))
        XCTAssertEqual(field(groups[1], "label"), .string("Feeling alone"))
        // Every taxes-tab pile member carries its pile name.
        guard case .array(let avoidEntries)? = field(groups[2], "entries") else {
            return XCTFail("avoid entries missing")
        }
        let pileNames = avoidEntries.compactMap { field($0, "pile") }
        XCTAssertEqual(pileNames, Array(repeating: .string("taxes tab"), count: 5))
    }

    // MARK: unclassified never enters a sentence

    func testUnclassifiedNeverAppearsInAnySentence() {
        var week = dense!
        // Reassign an entire cluster to unclassified — it stays in the
        // totals and vanishes from every sentence, caption, and thread row.
        var assignments = week.clusters!.assignments
        for (key, value) in assignments where value == .gap {
            assignments[key] = .unclassified
        }
        week.clusters = WeekInstance.Clusters(assignments: assignments)
        let report = render(week)
        for section in report.sections {
            for block in section.blocks ?? [] {
                XCTAssertFalse(block.text.lowercased().contains("unclassified"),
                               "\(section.key.rawValue)/\(block.templateID)")
            }
            for chip in section.chips ?? [] {
                XCTAssertFalse((chip.caption ?? "").lowercased().contains("unclassified"))
            }
        }
        // Totals keep counting it…
        XCTAssertEqual(section(report, .header).blocks?.first?.text,
                       "You reached for Instagram 191 times. You paused to say why 148 times.")
        // …while the top cluster and thread count step around it.
        XCTAssertEqual(section(report, .reasons).blocks?.first?.text,
                       "148 reasons, 5 threads.")
        let tension = section(report, .answersEcho).blocks?.first?.text ?? ""
        XCTAssertTrue(tension.hasSuffix("This week the log leaned Feeling alone."),
                      "top cluster skips unclassified: \(tension)")
    }

    // MARK: Slot-or-die

    func testUnfilledSlotKillsTheSentence() throws {
        let t = try StudyTestData.templates()
        XCTAssertNil(t.fill("header.summary", ["app": "Instagram"]),
                     "missing slots kill the sentence")
        XCTAssertNil(t.fill("no.such.template", [:]))
        XCTAssertNotNil(t.fill("header.summary",
                               ["app": "Instagram", "reaches_total": "191",
                                "logged_total": "148"]))
        // The sharper-question door declares {sharper}, which no week
        // instance can fill — it must die, not pad.
        XCTAssertNil(t.fill("doors.sharper_question", ["cluster_count": "41"]))
    }

    func testSlotValuesAreNeverRescanned() throws {
        let t = try StudyTestData.templates()
        let block = try XCTUnwrap(t.fill("intention.echo",
                                         ["intention_quote": "open {app} less"]))
        XCTAssertEqual(block.text, "\"open {app} less\"",
                       "a brace in user text flows through verbatim (lint catches it)")
    }

    // MARK: Renderer edges

    func testDissolvedPileLosesItsNameAndItsOutcome() throws {
        var week = dense!
        // Corrupt the sourdough pile's name: it dissolves into check, its
        // "more" outcome is ignored, and its members fall to the bare
        // check tail (sorted "same").
        week.piles = week.piles!.map { pile in
            guard pile.id == "sourdough-thread" else { return pile }
            var bad = pile
            bad.name = "the bread correspondent"
            return bad
        }
        let report = render(week)
        let summary = section(report, .sortSummary)
        guard case .object(let root)? = summary.data,
              case .object(let tallies)? = root["sort_tallies"] else {
            return XCTFail("sort_tallies missing")
        }
        XCTAssertEqual(tallies["more"], .int(12))
        XCTAssertEqual(tallies["same"], .int(30))
        XCTAssertEqual(tallies["less"], .int(80))
        // And no record entry carries the invented name.
        let encoded = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains("bread correspondent"))
        XCTAssertFalse(encoded.contains("sourdough-thread"))
    }

    func testButtonsReflectionsAreExcludedFromChipsAndTitle() {
        var week = dense!
        // Make the user's picked quote a buttons-method reflection: it is
        // ineligible for verbatim quoting (0071), so the pick dissolves and
        // quotes/share_card hide.
        let pickID = week.closing!.shareCardQuoteId!
        week.reaches = week.reaches.map { reach in
            guard reach.id == pickID else { return reach }
            var r = reach
            r.inputMethod = "buttons"
            return r
        }
        let report = render(week)
        XCTAssertTrue(section(report, .shareCard).hidden)
        XCTAssertTrue(section(report, .quotes).hidden)
    }

    func testReportSchemaConstantsHold() {
        let report = render(dense)
        XCTAssertEqual(report.schema, 1)
        XCTAssertEqual(report.meta.packID, "instagram")
        XCTAssertEqual(report.meta.appName, "Instagram")
        XCTAssertEqual(report.meta.weekIndex, 1)
        XCTAssertEqual(report.meta.dateRange, "Aug 17-23")
        XCTAssertEqual(report.sections.count, 15)
    }
}
