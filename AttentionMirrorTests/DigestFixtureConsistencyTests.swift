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
    static let completeLogFamilies =
        ["freeform-week", "freeform-terse-week", "freeform-essay-week",
         "freeform-scattered-week"]
        + DigestFixtures.sagaNames

    /// One parsed "Mon | 9:12pm | Instagram | words" row (0054: no outcome column).
    private struct LogRow {
        let app: String
        let hour: Int

        init?(_ raw: String) {
            let cols = raw.components(separatedBy: " | ")
            guard cols.count == 4,
                  let match = cols[1].wholeMatch(of: /(\d+):\d+(am|pm)/),
                  let h = Int(match.1) else { return nil }
            app = cols[2]
            hour = h % 12 + (match.2 == "pm" ? 12 : 0)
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
            }

            // The histogram is the log, bucketed.
            var histogram = Array(repeating: 0, count: 24)
            for row in rows { histogram[row.hour] += 1 }
            XCTAssertEqual(histogram, digest.hourHistogram, name)
        }
    }

    func testSagaWeekFourEarnsItsShowcaseRole() throws {
        // The 0045 card deck needs material: a full-size log and the sleep
        // reversal (only one after-midnight reach against the prior week's five).
        let week4 = try DigestFixtures.load("saga-week-4")
        XCTAssertEqual(week4.reachLog?.count, 70)
        XCTAssertEqual(week4.hourHistogram[0], 1, "the contradiction week 3 sets up")
        XCTAssertTrue(week4.reflections?.contains { $0.count > 800 } ?? false,
                      "at least one essay-length answer")
    }

}
