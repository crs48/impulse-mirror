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

    func testSagaHistoryRowsMatchSiblingWeeks() throws {
        // Numeric history is data, so saga fixtures may carry it — but every
        // row must quote the exact totals of the sibling week it summarizes,
        // oldest first: "week of Jun 28 | 40 | 31 | Instagram".
        let weeks = try DigestFixtures.sagaNames.map { try DigestFixtures.load($0) }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let label = DateFormatter()
        label.locale = Locale(identifier: "en_US_POSIX")
        label.dateFormat = "MMM d"

        for (index, week) in weeks.enumerated() {
            let expected = weeks[..<index].map { sibling in
                let day = label.string(from: df.date(from: sibling.weekEnding)!)
                return "week of \(day) | \(sibling.totalReaches) | "
                     + "\(sibling.totalOpens) | \(sibling.apps[0].app)"
            }
            XCTAssertEqual(week.history ?? [], expected,
                           DigestFixtures.sagaNames[index])
        }
    }

    func testSagaWeekFourEarnsItsShowcaseRole() throws {
        // The 0045 card deck needs material: trend notes, walk-away wins,
        // a full-size log, and the sleep reversal (only one after-midnight
        // reach against the prior week's five).
        let week4 = try DigestFixtures.load("saga-week-4")
        XCTAssertFalse(week4.trendNotes?.isEmpty ?? true)
        XCTAssertEqual(week4.reachLog?.count, 70)
        XCTAssertEqual(week4.hourHistogram[0], 1, "the contradiction week 3 sets up")
        XCTAssertGreaterThanOrEqual(
            week4.apps.reduce(0) { $0 + ($1.reaches - $1.opens) }, 10,
            "walk-away card material")
        XCTAssertTrue(week4.reflections?.contains { $0.count > 800 } ?? false,
                      "at least one essay-length answer")
    }

    // MARK: - pastReviewNote (0046)

    func testPastReviewNoteRendersTheNoteLineFormat() {
        let review = WeeklyReview(
            headline: "The application went out Thursday.",
            changed: ["Reddit fell to 12 reaches, down from 19 last week.",
                      "Second change.", "Third change never rides."],
            steady: ["The Sunday scroll held."],
            noticing: "Once the deadline passed, your answers stopped naming a reason.",
            paragraph: nil)
        let note = pastReviewNote(from: review, weekEnding: "2026-07-12")
        XCTAssertEqual(note,
            "Jul 12: \"The application went out Thursday.\" "
            + "Noticed: Once the deadline passed, your answers stopped naming a reason. "
            + "Changed: Reddit fell to 12 reaches, down from 19 last week. "
            + "Changed: Second change.")

        // A sparse review still renders: steady fills the bullet slots.
        let sparse = WeeklyReview(headline: "A quiet week.", changed: [],
                                  steady: ["Reddit held at 9."],
                                  noticing: "", paragraph: nil)
        XCTAssertEqual(pastReviewNote(from: sparse, weekEnding: "2026-06-28"),
                       "Jun 28: \"A quiet week.\" Steady: Reddit held at 9.")

        // StoredReview.noteLine delegates to the same function, so the lab's
        // chained saga run and the production memory loop can never drift.
        let stored = StoredReview(weekEnding: "2026-07-12", generatedAt: Date(),
                                  writer: "template",
                                  digest: try! DigestFixtures.load("saga-week-3"),
                                  review: review, viewedAt: nil)
        XCTAssertEqual(stored.noteLine,
                       pastReviewNote(from: review, weekEnding: "2026-07-12"))
    }

    func testPastReviewNoteRoundTripsThroughTheNumeralGate() throws {
        // An injected note's numerals must be quotable by the next review:
        // pastReviews feeds allNumerals, so whatever the note says — counts
        // the model quoted, the date label — clears the lint once it rides
        // in the digest. This is the chained saga run's write path.
        var digest = try DigestFixtures.load("saga-week-4")
        let note = pastReviewNote(
            from: WeeklyReview(headline: "55 reaches, later than ever.",
                               changed: ["5 reaches landed after midnight."],
                               steady: [], noticing: "The reasons are gone.",
                               paragraph: nil),
            weekEnding: "2026-07-12")
        digest.pastReviews = [note]
        XCTAssertTrue(Set(note.numerals).isSubset(of: digest.allNumerals))
        // And the layer renders into the document the model actually sees.
        XCTAssertTrue(DigestDocument.render(digest)
            .contains("What your past reviews said:\n- Jul 12:"))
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
