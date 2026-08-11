import XCTest
import SwiftData
@testable import AttentionMirror

/// What the app actually writes into a weekly digest (0055). The fixtures are
/// recordings of this, so if these expectations move, the fixtures are wrong
/// too — and `regen-fixtures.py` has to move with them.
@MainActor
final class RealWeekDigestTests: XCTestCase {

    private func makeContext() -> ModelContext {
        let schema = Schema([Target.self, Reach.self, WebTarget.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// A rambling spoken answer reaches the writer WHOLE. It used to be clipped
    /// to 60 characters, which cut most answers mid-word — the reflections
    /// layer only rescues eight a week, so everything else arrived as a
    /// fragment. The reason in full is the product (Ananta, 0055).
    func testTheUsersWordsAreCarriedWholeIntoTheLog() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        let essay = "honestly I do not know, I picked it up because the room went "
            + "quiet and I did not want to sit in that, and then twenty minutes "
            + "were gone and I still did not want to sit in it"
        XCTAssertGreaterThan(essay.count, 60, "the answer must exceed the old clip")

        // Enough reaches to clear the evidence floor, one of them the essay.
        for i in 0..<12 {
            let r = Reach(target: target,
                          at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                          surface: Surface.appIntent.rawValue, intercepted: true,
                          reflection: i == 0 ? essay : nil)
            ctx.insert(r)
        }
        try ctx.save()

        let digest = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))
        let log = try XCTUnwrap(digest.reachLog)

        let row = try XCTUnwrap(log.first { $0.contains("honestly I do not know") },
                                "the essay answer must appear in the log")
        XCTAssertTrue(row.hasSuffix(essay),
                      "carried whole and verbatim, not clipped: \(row)")
        XCTAssertFalse(log.contains { $0.hasSuffix("...") },
                       "nothing in the log is truncated any more")
    }

    /// The row is one line of a markdown table, so the separator and any
    /// newline the user typed are the only things allowed to change.
    func testAWordyAnswerCannotBreakTheRowFormat() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)

        let hostile = "first thought | second thought\nand a new line\n\nand another"
        for i in 0..<12 {
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: i == 0 ? hostile : nil))
        }
        try ctx.save()

        let digest = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))
        for row in try XCTUnwrap(digest.reachLog) {
            XCTAssertEqual(row.components(separatedBy: " | ").count, 4,
                           "exactly four columns: \(row)")
            XCTAssertFalse(row.contains("\n"), "a row is one line: \(row)")
        }
        let row = try XCTUnwrap(digest.reachLog?.first { $0.contains("first thought") })
        XCTAssertTrue(row.contains("first thought / second thought"),
                      "the separator is escaped, the words survive")
        XCTAssertTrue(row.contains("and a new line and another"),
                      "newlines collapse to spaces rather than losing text")
    }

    /// A skipped reflection is recorded as a skip, in the app's own words.
    func testASkippedReflectionReadsAsNoReasonGiven() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "TikTok", urlScheme: "tiktok", sortOrder: 0)
        ctx.insert(target)
        for i in 0..<12 {
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        try ctx.save()

        let digest = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertTrue(try XCTUnwrap(digest.reachLog).allSatisfy { $0.hasSuffix("no reason given") })
        XCTAssertTrue(digest.loggedAnswers.isEmpty, "no words means nothing to quote")
    }

    /// Web reflections stay out of the review while web is parked (0066).
    ///
    /// The digest is the one thing that leaves the device with the user's words
    /// in it. With no Sites screen and a per-app journal, a reflection written
    /// against a website can no longer be read or deleted anywhere in the app —
    /// so shipping it to the AI provider every week would be sending words the
    /// user has no control over. It stays in the store; it just stops leaving.
    func testWebReflectionsAreExcludedFromTheDigest() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        let site = WebTarget(host: "reddit.com", displayName: "Reddit")
        ctx.insert(target)
        ctx.insert(site)

        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-3_600),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "app words that belong in the review"))
        ctx.insert(Reach(webTarget: site, at: now.addingTimeInterval(-7_200),
                         surface: Surface.safariExt.rawValue, intercepted: true,
                         reflection: "site words that must not leave the device"))
        try ctx.save()

        let digest = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))
        let log = try XCTUnwrap(digest.reachLog)

        XCTAssertTrue(log.contains { $0.contains("app words that belong in the review") })
        XCTAssertFalse(log.contains { $0.contains("site words") },
                       "a web reflection must never reach the writer while web is parked")
        XCTAssertFalse(log.contains { $0.contains("Reddit") },
                       "nor its host, which is equally the user's business")
        XCTAssertFalse(digest.apps.contains { $0.app == "Reddit" })
    }

    /// A reach belonging to neither an app nor a site is excluded too.
    ///
    /// The first cut of the filter tested only `webTarget == nil`, which let
    /// these through — and they are exactly as unreachable as web ones, since the
    /// journal is keyed on a `Target`. `appName` would have shipped the words
    /// under the literal bucket "an app". The corpus has always used the stronger
    /// test; the digest matches it now.
    func testReachesWithNoTargetAtAllAreExcludedFromTheDigest() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-3_600),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "words with a home"))
        ctx.insert(Reach(at: now.addingTimeInterval(-7_200),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "orphan words of unknown provenance"))
        try ctx.save()

        let digest = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))
        let log = try XCTUnwrap(digest.reachLog)

        XCTAssertTrue(log.contains { $0.contains("words with a home") })
        XCTAssertFalse(log.contains { $0.contains("orphan words") },
                       "unknown provenance is not a licence to include")
        XCTAssertFalse(digest.apps.contains { $0.app == "an app" },
                       "and no bucket named for the absence of a target")
    }

    /// A week whose reaches were all web settles as silent rather than producing
    /// a review about a parked surface. Terminal by design — `outbox.settle` —
    /// so un-parking web later does not regenerate it. Pinned because it is a
    /// behaviour change, not an implementation detail.
    func testAWeekOfOnlyWebReachesYieldsNoDigest() throws {
        let ctx = makeContext()
        let now = Date()
        let site = WebTarget(host: "reddit.com", displayName: "Reddit")
        ctx.insert(site)
        for i in 0..<3 {
            ctx.insert(Reach(webTarget: site,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.safariExt.rawValue, intercepted: true,
                             reflection: "site words"))
        }
        try ctx.save()

        XCTAssertNil(try RealWeekDigest.build(ctx: ctx, now: now),
                     "nothing the writer is allowed to see means no digest at all")
    }

    /// A guided reflection is a real reason and belongs in the log the writer
    /// reads (0071). What it is not is prose the user wrote, so it stays out
    /// of the set the `ownWords` card may put in quotation marks — otherwise
    /// the review quotes the app back at the person who tapped three chips.
    func testGuidedSentencesStayInTheLogAndOutOfTheQuotes() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        let composed = "I opened Instagram without meaning to. Right now I am killing time."
        let theirOwn = "wanted to see if she replied"
        let edited = "I opened Instagram on purpose. Also I have been avoiding my inbox."

        for i in 0..<12 {
            let words: String?
            let method: String?
            switch i {
            case 0:  words = composed; method = InputMethod.buttons.rawValue
            case 1:  words = theirOwn; method = InputMethod.typed.rawValue
            case 2:  words = edited;   method = InputMethod.mixed.rawValue
            default: words = nil;      method = nil
            }
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: words, inputMethod: method))
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertTrue(digest.loggedAnswers.contains(composed),
                      "the writer still gets to read why they reached")
        XCTAssertFalse(digest.quotable.contains(composed),
                       "a sentence the app composed is not the user's own words")
        XCTAssertTrue(digest.quotable.contains(theirOwn))
        XCTAssertTrue(digest.quotable.contains(edited),
                      "once they edit it, it is theirs and it is quotable")
    }

    /// The whole reason `quotableAnswers` had to be supplied by this type
    /// rather than derived: a digest reads its answers back out of rendered
    /// log rows and has never known how a reflection was entered.
    func testAGuidedOnlyWeekHasALogAndNothingToQuote() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        for i in 0..<12 {
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: "I opened Instagram on purpose.",
                             inputMethod: InputMethod.buttons.rawValue))
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertEqual(digest.loggedAnswers.count, 12)
        XCTAssertTrue(digest.quotable.isEmpty)
        XCTAssertFalse(CardComposer.manifest(for: digest).contains { $0.kind == .ownWords },
                       "no honest quote means no quote card, not a template in quote marks")
    }

    /// The words go to the provider **once**.
    ///
    /// `quotableAnswers` is a subset of the reach log, so a `numbersOnly` that
    /// forgot to strip it would send every quotable reflection a second time,
    /// inside the fenced JSON block whose whole contract is that it holds
    /// numbers. No fixture can catch that — every fixture predates the field
    /// and encodes it as absent — so this test builds a real week instead,
    /// which is exactly how it was missed the first time.
    func testTheDocumentCarriesEachReflectionOnlyOnce() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        let words = "wanted to see if she replied"
        for i in 0..<12 {
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: i == 0 ? words : nil,
                             inputMethod: i == 0 ? InputMethod.typed.rawValue : nil))
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertEqual(digest.quotable, [words], "the week has one quotable line")
        XCTAssertNil(digest.numbersOnly.quotableAnswers,
                     "the numbers block carries no qualitative layer")

        let document = DigestDocument.render(digest)
        XCTAssertEqual(document.components(separatedBy: words).count - 1, 1,
                       "the reflection reaches the provider once, in the log")
    }

    /// A quote has to be byte-identical to the log row it came from, or the
    /// card is quoting a string that appears nowhere in the document the model
    /// was handed.
    func testAQuoteMatchesItsLogRowExactly() throws {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        let messy = "bored  | again\nand the room went quiet"
        for i in 0..<12 {
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: i == 0 ? messy : nil,
                             inputMethod: i == 0 ? InputMethod.typed.rawValue : nil))
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertEqual(digest.quotable, digest.loggedAnswers,
                       "one normalisation, used by both")
    }
}
