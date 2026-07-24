import XCTest
@testable import AttentionMirror

/// 0046 — fixtures must be internally coherent: the qualitative layers are
/// presented to the model as complete, so their arithmetic must agree with
/// the Numbers block exactly. At 70 hand-authored rows per week, eyeballs
/// stop catching drift; this file is what replaces them.
///
/// Strictness is scoped to the families whose logs claim completeness (the
/// freeform family and the saga). The older structured fixtures carry
/// deliberately partial sample logs and keep the weaker invariants in
/// `ReviewTests.testFixturesAreInternallyConsistent`.
final class DigestFixtureConsistencyTests: XCTestCase {

    /// One-row-per-counted-reach by contract (0046).
    static let completeLogFamilies = [
        "freeform-week", "freeform-terse-week", "freeform-essay-week",
    ]

    /// One parsed "Mon | 9:12pm | Instagram | reason | opened…" row.
    private struct LogRow {
        let app: String
        let hour: Int
        let opened: Bool

        init?(_ raw: String) {
            let cols = raw.components(separatedBy: " | ")
            guard cols.count == 5,
                  let match = cols[1].wholeMatch(of: /(\d+):\d+(am|pm)/),
                  let h = Int(match.1) else { return nil }
            app = cols[2]
            hour = h % 12 + (match.2 == "pm" ? 12 : 0)
            opened = cols[4].hasPrefix("opened")
        }
    }

    func testFixturesNeverStorePastReviews() throws {
        // The past-review layer is generated-only (0046): a past review
        // exists after a generation, so no fixture may bake one in.
        for (name, digest) in try DigestFixtures.all() {
            XCTAssertNil(digest.pastReviews, name)
        }
    }

    func testCompleteLogFamiliesAreExact() throws {
        for name in Self.completeLogFamilies {
            let digest = try DigestFixtures.load(name)
            let rows = try XCTUnwrap(digest.reachLog, name).map { raw in
                try XCTUnwrap(LogRow(raw), "\(name): unparsable row: \(raw)")
            }

            // One row per counted reach, in total and per app.
            XCTAssertEqual(rows.count, digest.totalReaches, name)
            for app in digest.apps {
                let appRows = rows.filter { $0.app == app.app }
                XCTAssertEqual(appRows.count, app.reaches, "\(name): \(app.app) reaches")
                XCTAssertEqual(appRows.filter(\.opened).count, app.opens,
                               "\(name): \(app.app) opens")
            }

            // The histogram is the log, bucketed.
            var histogram = Array(repeating: 0, count: 24)
            for row in rows { histogram[row.hour] += 1 }
            XCTAssertEqual(histogram, digest.hourHistogram, name)
        }
    }

    func testHistoryRowsAreWellFormed() throws {
        // "week of Jun 28 | 40 | 31 | Instagram" — four columns, numerals in
        // the middle two. (Cross-checking saga rows against their sibling
        // weeks' actual totals lives in testSagaHistoryRowsMatchSiblings.)
        for (name, digest) in try DigestFixtures.all() {
            for row in digest.history ?? [] {
                let cols = row.components(separatedBy: " | ")
                XCTAssertEqual(cols.count, 4, "\(name): history row shape: \(row)")
                XCTAssertTrue(cols[0].hasPrefix("week of "), "\(name): \(row)")
                XCTAssertNotNil(Int(cols[1]), "\(name): \(row)")
                XCTAssertNotNil(Int(cols[2]), "\(name): \(row)")
            }
        }
    }
}
