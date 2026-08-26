import XCTest
import SwiftUI
@testable import ImpulseMirror

/// The report view's contract with the report document (0083 WP7), proven
/// against both frozen goldens:
///
/// 1. **Structure** — visible sections appear in canonical document order;
///    hidden sections produce NOTHING except the one meta `hidden_note`
///    line; section numbering renumbers over what is visible (board 1c vs
///    3a).
/// 2. **No invented text** — the model's full line inventory is walked:
///    every `.document` line exists verbatim in the document, every
///    `.chrome` line is design-specified `ReportChrome` vocabulary, and
///    every `.dataDerived` line is pure numeric formatting. Walked on the
///    view model, not pixels, so the invariant survives restyling.
/// 3. **Share export** — the share card renders through the generalized
///    `ShareImageRenderer` at the story geometry.
@MainActor
final class ReportViewTests: XCTestCase {

    private func golden(_ name: String) throws -> StudyReport {
        let data = try Data(contentsOf: StudyTestData.repoURL("Packs/Fixtures/\(name)"))
        return try JSONDecoder().decode(StudyReport.self, from: data)
    }

    private func dense() throws -> StudyReport {
        try golden("report_instagram_dense.golden.json")
    }

    private func sparse() throws -> StudyReport {
        try golden("report_claude_sparse.golden.json")
    }

    // MARK: - 1. Structure

    func testDenseGoldenSectionOrderAndHiddenCollapse() throws {
        let model = StudyReportModel(document: try dense())

        XCTAssertEqual(model.sections.map(\.key), [
            .header, .sortSummary, .counts, .rhythm, .reasons, .quotes,
            .answersEcho, .anomalies, .doors, .shareCard, .intention,
            .fullRecord, .footer,
        ])
        // The hidden pair (delta, archive) collapses into the meta note.
        XCTAssertEqual(model.hiddenNote, "2 sections not shown. Nothing to report.")
        XCTAssertFalse(model.sections.contains { $0.key == .delta || $0.key == .archive })
    }

    func testSparseGoldenSectionOrderAndHiddenCollapse() throws {
        let model = StudyReportModel(document: try sparse())

        XCTAssertEqual(model.sections.map(\.key), [
            .header, .counts, .reasons, .answersEcho, .intention, .footer,
        ])
        XCTAssertEqual(model.hiddenNote, "9 sections not shown. Nothing to report.")
    }

    /// Numbering is computed over VISIBLE numbered sections, exactly as the
    /// boards renumber between 1c (unsorted) and 3a (sorted): the dense
    /// sorted week leads with WHERE YOU POINTED YOURSELF as 01; the sparse
    /// week's THE COUNT takes 01 because nothing sits above it.
    func testSectionNumberingRenumbersOverVisibleSections() throws {
        let denseKickers = StudyReportModel(document: try dense())
            .sections.compactMap(\.kicker)
        XCTAssertTrue(denseKickers.contains("01 · WHERE YOU POINTED YOURSELF"))
        XCTAssertTrue(denseKickers.contains("02 · THE COUNT"))
        XCTAssertTrue(denseKickers.contains("03 · THE RHYTHM"))
        XCTAssertTrue(denseKickers.contains("04 · WHY YOU REACHED"))
        XCTAssertTrue(denseKickers.contains("05 · IN YOUR WORDS"))
        XCTAssertTrue(denseKickers.contains("06 · WHAT THE MIRROR NOTICED"))
        XCTAssertTrue(denseKickers.contains("07 · IF YOU WANTED"))

        let sparseKickers = StudyReportModel(document: try sparse())
            .sections.compactMap(\.kicker)
        XCTAssertTrue(sparseKickers.contains("01 · THE COUNT"))
        XCTAssertTrue(sparseKickers.contains("02 · WHY YOU REACHED"))
        XCTAssertFalse(sparseKickers.contains { $0.hasSuffix("THE RHYTHM") })
    }

    /// Verdict tags render only when the document carries them (board 3a);
    /// the sparse unsorted week's threads carry none.
    func testThreadVerdictsFollowTheDocument() throws {
        guard case .threads(let denseThreads)? = StudyReportModel(document: try dense())
            .sections.first(where: { $0.key == .reasons })?.payload
        else { return XCTFail("dense reasons payload missing") }
        XCTAssertEqual(denseThreads.count, 6)
        XCTAssertTrue(denseThreads.allSatisfy { $0.verdict != nil })
        XCTAssertEqual(denseThreads.first?.verdict, .less)

        guard case .threads(let sparseThreads)? = StudyReportModel(document: try sparse())
            .sections.first(where: { $0.key == .reasons })?.payload
        else { return XCTFail("sparse reasons payload missing") }
        XCTAssertTrue(sparseThreads.allSatisfy { $0.verdict == nil })
    }

    /// The chart payloads come straight from the section data: 7 day bars
    /// summing to the header's reach count, 24 hour bars with the band the
    /// sentence names highlighted (5 PM to 10 PM → hours 17..<22).
    func testChartPayloadsMirrorTheSectionData() throws {
        let model = StudyReportModel(document: try dense())

        guard case .days(let days)? = model.sections
            .first(where: { $0.key == .counts })?.payload
        else { return XCTFail("counts payload missing") }
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.reduce(0) { $0 + $1.value }, 191)
        // Tuesday (index 1, count 9) is the callout's outlier.
        XCTAssertEqual(days.firstIndex(where: \.isOutlier), 1)

        guard case .hours(let values, let highlighted)? = model.sections
            .first(where: { $0.key == .rhythm })?.payload
        else { return XCTFail("rhythm payload missing") }
        XCTAssertEqual(values.count, 24)
        XCTAssertEqual(highlighted, Set(17..<22))
    }

    /// The share card keys on gate D2/D3: the title block is the user's
    /// picked quote, and the stat chips carry skip rate — never turn-backs.
    func testShareCardCarriesQuoteTitleAndSkipRate() throws {
        let model = StudyReportModel(document: try dense())
        guard let section = model.sections.first(where: { $0.key == .shareCard })
        else { return XCTFail("share card missing") }

        let title = section.blocks.first { $0.templateID == "share_card.title" }
        XCTAssertNotNil(title)
        XCTAssertTrue(title?.text.contains("MARATHON SIGNUP") == true)

        guard case .shareStats(let stats) = section.payload
        else { return XCTFail("share stats missing") }
        XCTAssertEqual(stats.map(\.label),
                       ["reaches", "peak hour", "skip rate", "threads"])
        XCTAssertEqual(stats.first { $0.label == "skip rate" }?.value, "23%")
    }

    /// The full record arrives grouped with every entry, ready for the
    /// disclosure tail (dense week: 6 groups, 148 rows).
    func testFullRecordGroupsCarryEveryEntry() throws {
        let model = StudyReportModel(document: try dense())
        guard case .record(let groups)? = model.sections
            .first(where: { $0.key == .fullRecord })?.payload
        else { return XCTFail("record payload missing") }
        XCTAssertEqual(groups.count, 6)
        XCTAssertEqual(groups.reduce(0) { $0 + $1.entries.count }, 148)
        XCTAssertEqual(groups.map(\.count), groups.map(\.entries.count))
    }

    // MARK: - 2. No invented text

    func testEveryLineComesFromTheDocumentOrSpecifiedChrome() throws {
        try assertNoInventedText(in: try dense())
        try assertNoInventedText(in: try sparse())
    }

    private func assertNoInventedText(in document: StudyReport) throws {
        let model = StudyReportModel(document: document)
        let documentStrings = Self.allStrings(in: document)
        let chrome = Self.chromeVocabulary(for: document)
        let numeric = try NSRegularExpression(pattern: "^×?[0-9]+%?$")

        XCTAssertFalse(model.lines.isEmpty)
        for line in model.lines {
            switch line.provenance {
            case .document:
                XCTAssertTrue(documentStrings.contains(line.text),
                              "view claims document text the document lacks: “\(line.text)”")
            case .chrome:
                XCTAssertTrue(chrome.contains(line.text),
                              "view-authored string outside the specified chrome: “\(line.text)”")
            case .dataDerived:
                let range = NSRange(line.text.startIndex..., in: line.text)
                XCTAssertNotNil(numeric.firstMatch(in: line.text, range: range),
                                "data-derived line is not pure numeric formatting: “\(line.text)”")
            }
        }
    }

    /// Every string the DOCUMENT carries: block texts, chip texts and
    /// captions, meta fields, and every string value in the free-form data.
    private static func allStrings(in document: StudyReport) -> Set<String> {
        var out: Set<String> = [document.meta.appName, document.meta.dateRange]
        if let note = document.meta.hiddenNote { out.insert(note) }
        for section in document.sections {
            for block in section.blocks ?? [] { out.insert(block.text) }
            for chip in section.chips ?? [] {
                out.insert(chip.text)
                if let caption = chip.caption { out.insert(caption) }
            }
            if let data = section.data { collectStrings(data, into: &out) }
        }
        return out
    }

    private static func collectStrings(_ value: JSONValue, into out: inout Set<String>) {
        switch value {
        case .string(let s): out.insert(s)
        case .array(let values): values.forEach { collectStrings($0, into: &out) }
        case .object(let object): object.values.forEach { collectStrings($0, into: &out) }
        default: break
        }
    }

    /// The full chrome vocabulary the design specifies, regenerated from
    /// `ReportChrome` for this document. A chrome line outside this set is
    /// an invented string.
    private static func chromeVocabulary(for document: StudyReport) -> Set<String> {
        var out: Set<String> = [
            ReportChrome.coverKicker,
            ReportChrome.share,
            ReportChrome.coverTitle(weekIndex: document.meta.weekIndex),
            ReportChrome.coverDateLine(document.meta.dateRange),
            ReportChrome.reachesUnit,
            ReportChrome.verdictMore, ReportChrome.verdictSame, ReportChrome.verdictLess,
            ReportChrome.statReaches, ReportChrome.statPeakHour,
            ReportChrome.statSkipRate, ReportChrome.statThreads,
            ReportChrome.markLine,
        ]
        out.formUnion(ReportChrome.dayLetters)
        out.formUnion(ReportChrome.hourAxisLabels)
        out.formUnion((1...10).map(ReportChrome.roman))
        for (key, name) in ReportChrome.numberedSectionNames {
            _ = key
            for ordinal in 1...ReportChrome.numberedSectionNames.count {
                out.insert(ReportChrome.numberedKicker(ordinal: ordinal, name: name))
            }
        }
        for key in SectionKey.allCases {
            if let kicker = ReportChrome.plainKicker(for: key, meta: document.meta) {
                out.insert(kicker)
            }
        }
        return out
    }

    // MARK: - 3. Share export

    func testShareCardExportsAtStoryGeometry() throws {
        let model = StudyReportModel(document: try dense())
        guard let section = model.sections.first(where: { $0.key == .shareCard }),
              case .shareStats(let stats) = section.payload
        else { return XCTFail("share card missing") }

        let cg = ShareImageRenderer.renderCG(
            ReportShareCardExportView(section: section, stats: stats),
            width: 360, height: 640, colorScheme: .dark)
        let image = try XCTUnwrap(cg)
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1920)
    }

    /// A per-block export renders at the page width with its natural
    /// height — the smoke test for the generalized renderer path every
    /// block share goes through.
    func testBlockExportRendersAtPageWidth() throws {
        let model = StudyReportModel(document: try dense())
        let cg = ShareImageRenderer.renderCG(
            ReportExportView(model: model, only: .counts),
            width: ReportLayout.exportWidth, colorScheme: .light)
        let image = try XCTUnwrap(cg)
        XCTAssertEqual(image.width, Int(ReportLayout.exportWidth) * 3)
        XCTAssertGreaterThan(image.height, 0)
    }

    /// The whole-report share survives the dense week: its @2x bitmap would
    /// cross the 8192px side limit (where ImageRenderer hands back a broken
    /// backing store), so the render clamps its scale. Both goldens must
    /// produce a share item.
    func testWholeReportShareRendersForBothGoldens() throws {
        for document in [try dense(), try sparse()] {
            let model = StudyReportModel(document: document)
            XCTAssertNotNil(ReportShareRender.item(for: .wholeReport, model: model),
                            "whole-report share failed for \(model.appName)")
        }
    }

    /// The card deck's renderer still honours its old contract (alive until
    /// the Wave 3 swap): same geometry, through the new shared machinery.
    func testWrappedShareCardRendererContractUnchanged() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let deck = CardDeck.template(for: digest)
        let entry = try XCTUnwrap(deck.manifest.first)
        let copy = try XCTUnwrap(deck.copy(for: entry))
        let card = ResolvedCard(entry: entry, copy: copy,
                                archetype: deck.archetype, digest: digest)
        let cg = try XCTUnwrap(ShareCardRenderer.renderCG(card))
        XCTAssertEqual(cg.width, 1080)
        XCTAssertEqual(cg.height, 1920)
    }
}
