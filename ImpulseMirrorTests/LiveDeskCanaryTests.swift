import XCTest
@testable import ImpulseMirror

/// The weekly canary (0056): the shipping code, the **production** desk, and the
/// **real** model, once a week, in CI.
///
/// This is the layer that answers "will next Sunday work". Everything below it
/// tests our beliefs against fakes; this one fails when the world changes
/// underneath us without a commit of ours — a retired model id, an exhausted
/// balance, a rotated management key, `PILOT_MODE` switched off and forgotten,
/// a ZDR endpoint that stopped existing for `REVIEW_MODEL`.
///
/// **Skipped unless `AM_LIVE_DESK=1`**, so PR CI never touches production and a
/// fresh clone never mints anything. `.github/workflows/review-canary.yml` is
/// the only thing that sets it.
///
/// From week two onward it exercises a **renewal** rather than a first mint,
/// because the canary's own key expires like everybody else's. That is the point
/// of running it weekly: renewal is the path a real install takes fifty-one
/// times a year, and the mint path once.
@MainActor
final class LiveDeskCanaryTests: XCTestCase {

    private var isLive: Bool {
        ProcessInfo.processInfo.environment["AM_LIVE_DESK"] == "1"
    }

    func testTheProductionDeskGrantsAKeyThatWritesARealReview() async throws {
        try XCTSkipUnless(isLive, "set AM_LIVE_DESK=1 to run against production")

        let env = ProcessInfo.processInfo.environment
        let canaryId = try XCTUnwrap(env["AM_CANARY_PILOT_ID"],
                                     "the canary needs a stable id, or it leaves an orphan "
                                     + "ledger row every week")
        // Start from nothing cached: a CI runner is a fresh device every time,
        // and we want the desk consulted, not a local cache.
        ProvisionedKey.clear()

        let endpoint = try XCTUnwrap(ServiceEndpoint.url(env["AM_CANARY_DESK_URL"]),
                                     "the canary needs an explicit HTTPS desk origin")
        let grant = try await ProvisionedKey.obtainPilot(
            id: canaryId, token: env["AM_PILOT_TOKEN"] ?? "", baseURL: endpoint)

        // 1 — the desk still sets an expiry. If this regresses, keys become
        // immortal again and the ~90-day cliff comes back in a new form.
        let life = try XCTUnwrap(grant.expiresAt).timeIntervalSinceNow / 86_400
        XCTAssertEqual(life, 10, accuracy: 1,
                       "the desk stopped setting a ten-day key expiry")

        // 2 — the model list is populated, so the writer has somewhere to fall.
        XCTAssertFalse(grant.modelList.isEmpty)

        // 3 — the real model writes a real review from a real fixture.
        let digest = try DigestFixtures.load("freeform-week")
        let writer = OpenRouterWriter.provisioned(
            key: grant.key,
            models: grant.modelList,
            systemPrompt: ReviewPrompt.text(version: ReviewPrompt.current))
        let review = try await writer.write(digest)

        // 4 — and it passes the same lint the shipping path applies.
        let verdict = ReviewLint.check(review, against: digest)
        XCTAssertTrue(verdict.passed, "lint: \(verdict)")

        // 5 — the deck is complete. Since 0056 an unfilled deck is a failed
        // generation, so this is the difference between a working model and one
        // that answers with prose and no card copy (0053's `deckMode` bug).
        XCTAssertNotNil(CardDeck.build(digest: digest, review: review),
                        "the model returned an incomplete deck")

        // 6 — and it is not the template wearing a model's name. This is the
        // only remaining job of `TemplateWriter` in the shipping codebase, and
        // the reason it is kept at all.
        let baseline = try await TemplateWriter().write(digest)
        XCTAssertNotEqual(review.headline, baseline.headline,
                          "the model's copy is byte-identical to the offline baseline")

        // 7 — the PRIMARY model wrote it, not a fallback. A primary quietly
        // broken for a month while the secondary carries every review is exactly
        // the thing a canary should not let pass silently.
        if let chain = writer as? ModelChainWriter {
            XCTAssertEqual(chain.name, grant.modelList[0],
                           "the primary model failed and a fallback carried the week")
        }

        ProvisionedKey.clear()
    }
}
