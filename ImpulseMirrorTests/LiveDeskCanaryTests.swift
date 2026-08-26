import XCTest
@testable import ImpulseMirror

/// The weekly canary (0056, re-pointed at the study desk by WP10): the
/// shipping client code against the **production** desk, once a week, in CI —
/// watching the two requests production actually makes now
/// (`/v1/study/provision` and `/v1/study/generate`; the weekly writer it used
/// to exercise retired with the 0080 swap).
///
/// This is the layer that answers "will the next paid report work". Every
/// other test asserts our beliefs against fakes; this one fails when the
/// world changes underneath us without a commit of ours — the routes
/// undeployed, Apple verification erroring instead of refusing, and above
/// all the Wave 1 retro's operational trap: `STUDY_INFERENCE_KEY` missing
/// from a deploy, which turns every paid report into one with no AI sections
/// and is invisible to `/healthz`.
///
/// Deliberately spend-free: garbage credentials only, so the desk refuses at
/// the door — no model call, no ledger row, no Apple sandbox purchase. The
/// refusal SHAPE is the assertion: a clean 403 proves the route is up and the
/// gate in front of the expensive thing is the one doing the refusing. What
/// this cannot watch is the model call itself (that needs a real credit —
/// flagged in the WP10 report as a possible desk-minted canary credit later).
///
/// **Skipped unless `AM_LIVE_DESK=1`**, so PR CI never touches production and
/// a fresh clone never posts anything. `.github/workflows/review-canary.yml`
/// is the only thing that sets it. `ProvisionedKey.deskBaseURL` resolves to
/// the production desk when no debug override is present, which is exactly
/// the address a shipping build uses.
@MainActor
final class LiveDeskCanaryTests: XCTestCase {

    private var isLive: Bool {
        ProcessInfo.processInfo.environment["AM_LIVE_DESK"] == "1"
    }

    /// `/v1/study/provision` is deployed and REFUSING, not erroring: a
    /// garbage JWS must come back as the clean 403 the client reads as
    /// `.missingKey` ("no study is coming from this proof"). A transport
    /// fault, a 500, or — worse — a 200 all fail the canary.
    func testTheProvisionRouteRefusesGarbageCleanly() async throws {
        try XCTSkipUnless(isLive, "set AM_LIVE_DESK=1 to run against production")

        do {
            _ = try await StudyPurchase.provision(jws: "canary-not-a-jws")
            XCTFail("the production desk provisioned a study from a garbage JWS")
        } catch ReviewError.missingKey {
            // 403 not_entitled — deployed, verifying, refusing. The canary's
            // green path.
        }
        // Any other throw propagates and fails the test: an unreachable desk
        // or a 5xx is exactly what this canary exists to catch.
    }

    /// `/v1/study/generate` is deployed, parses a real client-shaped request,
    /// and — the load-bearing half — has its inference key. The desk checks
    /// `STUDY_INFERENCE_KEY` BEFORE the credit lookup, so the two refusals
    /// are distinguishable from out here: 403 `unknown_credit` means the key
    /// is configured and the ledger was consulted (green); 503 `unconfigured`
    /// means a deploy forgot the key and every paid report is quietly
    /// shipping without its AI sections (the alert).
    func testTheGenerateRouteIsConfiguredAndRefusesAnUnknownCredit() async throws {
        try XCTSkipUnless(isLive, "set AM_LIVE_DESK=1 to run against production")

        // A minimal, contract-valid request (schema 1, one classify question,
        // one reflection) — the desk must get past body validation to the
        // credit gate, or a 400 would masquerade as health.
        let request = StudyDeskClient.QuestionRequest(
            family: "social_feed",
            questions: [.init(kind: "classify", reflections: [
                StudyDeskClient.QuestionRequest.reflection(id: UUID(),
                                                           text: "canary"),
            ])])

        do {
            _ = try await StudyDeskClient.generate(credit: "canary-unknown-credit",
                                                   request: request)
            XCTFail("the production desk generated for an unknown credit")
        } catch ReviewError.missingKey {
            // 403 unknown_credit — configured, ledger consulted, refused at
            // the right gate. Green.
        } catch ReviewError.upstream(let status, _) {
            if status == 503 {
                XCTFail("503 from /v1/study/generate — STUDY_INFERENCE_KEY is "
                        + "missing from the deploy (the Wave 1 retro's "
                        + "prerequisite), or the desk is down")
            } else {
                XCTFail("unexpected /v1/study/generate status \(status) — "
                        + "a 400 here means the frozen wire contract and the "
                        + "deployed zod schema no longer agree")
            }
        }
    }
}
