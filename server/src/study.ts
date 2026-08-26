import { randomBytes } from "node:crypto";
import { readFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { OpenRouterError } from "./openrouter.js";
import {
  TAXONOMY_IDS,
  studyAnswer,
  type StudyAnswer,
  type StudyQuestionRequest,
} from "./contracts/study.js";
import type { Deps } from "./desk.js";

/// The week-study desk (0079/0082, WP4): the purchase-time provision that
/// replaces generate-time entitlement for consumables, and the one
/// section-question generate call of 0080 finding 3.
///
/// Deliberately a separate module from desk.ts, for 0053's reason: the
/// subscription's `issueKey` is scheduled for deletion (WP10), and the studies
/// must not be surgery on it — or casualties of its removal.
///
/// ## The trust boundary, stated honestly
///
/// The desk has no accounts and no device ids, so what it can and cannot
/// enforce is fixed by that:
///
/// - **It CAN prove a purchase happened**: Apple's signature over the JWS,
///   checked offline, product id in `STUDY_PRODUCT_IDS`.
/// - **It CAN make each purchase worth exactly one study**: `transaction_id`
///   is unique at the database level, and a replayed JWS gets the SAME credit
///   back rather than a second one. That replay is a feature, not a leak — it
///   is how a device that lost its local record (crash before persist,
///   reinstall) recovers its study.
/// - **It CANNOT enforce the tier-selection rule** ($14.99 first study,
///   $9.99 repeats — 0082 finding 4): "has this device ever had a study" is a
///   question only the device can answer. The client picks the product; the
///   desk verifies the purchase is real and RECORDS which tier actually paid,
///   so the ledger stays honest about revenue even when a client bug is not.
/// - **A leaked credit is bounded, not prevented**: `generations` counts model
///   calls per credit against `STUDY_GENERATION_CAP`, and the per-IP limiter
///   in index.ts brakes the door. The true ceiling, as everywhere in this
///   desk, is the inference key's own spend cap.

// ---------------------------------------------------------------------------
// Provision
// ---------------------------------------------------------------------------

export type StudyTier = "first" | "repeat";

/// Which tier a product id sells. The two shipped ids end in `.first` and
/// `.repeat`; anything configured into STUDY_PRODUCT_IDS without the `.first`
/// suffix is a repeat-tier product, which is the safe default (the cheaper
/// representation).
export function tierFor(productId: string): StudyTier {
  return productId.endsWith(".first") ? "first" : "repeat";
}

export type StudyProvisionResult =
  | {
      ok: true;
      credit: string;
      tier: StudyTier;
      transactionId: string;
      /// True when this transaction had already been provisioned — the
      /// idempotent replay, i.e. the recovery path working.
      replay: boolean;
    }
  | { ok: false; reason: "not_entitled" };

/// Verify a consumable's JWS and issue (or re-issue) its study credit.
///
/// Contrast `issueKey`: there the proof is queried at generate time and must
/// carry a live `expiresDate`; a consumable has neither, so the handshake
/// moved to purchase time (0079 finding 1) and the per-transaction ledger row
/// replaced the expiry check. `transactionId` — not `originalTransactionId` —
/// keys the row: Apple mints a fresh one per consumable purchase, which is
/// exactly the one-purchase-one-study granularity the ledger wants.
export async function provisionStudy(
  deps: Deps,
  jws: string,
): Promise<StudyProvisionResult> {
  const txn = await deps.apple.verify(jws);

  const valid =
    txn != null &&
    typeof txn.productId === "string" &&
    deps.env.STUDY_PRODUCT_IDS.includes(txn.productId) &&
    typeof txn.transactionId === "string";

  if (!valid || txn == null || txn.transactionId == null) {
    // Same refusal vocabulary as the key routes: from the client's side this
    // is "no study is coming from this proof", whatever the cause — garbage
    // token, someone else's app, or the subscription products, which are
    // deliberately NOT study products.
    return { ok: false, reason: "not_entitled" };
  }

  const transactionId = txn.transactionId;
  const prior = await deps.ledger.findStudy(transactionId);
  if (prior) {
    return {
      ok: true,
      credit: prior.credit,
      tier: prior.tier as StudyTier,
      transactionId,
      replay: true,
    };
  }

  const stored = await deps.ledger.insertStudy({
    transactionId,
    productId: txn.productId!,
    tier: tierFor(txn.productId!),
    // Opaque, desk-minted, unguessable. The credit proves "this purchase" to
    // the generate route without carrying anything about the person; it is
    // stored in the ledger because re-issuing the SAME credit on replay is
    // the idempotency contract.
    credit: randomBytes(24).toString("base64url"),
  });
  // `insertStudy` read back after an insert-if-absent, so a race with another
  // provision of the same transaction converges here on the winner's row.
  return {
    ok: true,
    credit: stored.credit,
    tier: stored.tier as StudyTier,
    transactionId,
    replay: false,
  };
}

// ---------------------------------------------------------------------------
// Generate
// ---------------------------------------------------------------------------

/// Model calls allowed per credit, over the study's whole life. The app makes
/// ONE generate call per study; the headroom is for honest retries after a
/// malformed answer or a dropped response. Not a rate limit — a bound on what
/// a leaked credit is worth.
export const STUDY_GENERATION_CAP = 25;

export type StudyGenerateResult =
  | { ok: true; answers: StudyAnswer[] }
  | { ok: false; reason: "unknown_credit" | "exhausted" | "unconfigured" };

/// Answer the section questions (0080 finding 3) for one study.
///
/// The shape of the guarantee: the model's output is parsed and each answer
/// validated INDEPENDENTLY against the frozen zod contracts — an invalid
/// answer is omitted, never repaired and never passed through. The device
/// re-validates on its side (`ClusterID` decoding throws on unknown ids), so
/// a desk bug cannot smuggle text into a report either; answers are ids into
/// data the device already holds.
///
/// Throws `OpenRouterError` when every model attempt failed upstream — the
/// route maps that to 503, same as the mint routes.
export async function generateStudy(
  deps: Deps,
  credit: string,
  request: StudyQuestionRequest,
): Promise<StudyGenerateResult> {
  const key = deps.env.STUDY_INFERENCE_KEY;
  if (key == null) return { ok: false, reason: "unconfigured" };

  const row = await deps.ledger.findStudyByCredit(credit);
  if (row == null) return { ok: false, reason: "unknown_credit" };

  // Counted BEFORE the model call, so a caller that never parses our answer
  // still spends its budget — the cap bounds inference, not successes.
  const used = await deps.ledger.bumpStudyGenerations(row.transactionId);
  if (used > STUDY_GENERATION_CAP) return { ok: false, reason: "exhausted" };

  const system = await classifyPrompt();
  const user = JSON.stringify({
    family: request.family,
    // The full taxonomy rather than a per-family slice: the frozen contract
    // validates against the whole enum, and a per-family allow-list here
    // would mean duplicating Packs/taxonomy.json's family structure in a
    // second place. Constraining the model harder is a classify-v2 quality
    // question, not a safety one — validation is the gate either way.
    allowed_cluster_ids: TAXONOMY_IDS,
    questions: request.questions,
  });

  // Walk the model list exactly as the app's ModelChainWriter does: a retired
  // or erroring primary costs one retry, not the study. Transport failures
  // fall through to the next model; a response that PARSES but validates to
  // nothing is a final answer (retrying a different model on invalid content
  // is a quality gamble the caller can take by calling again).
  const models = [deps.env.REVIEW_MODEL, ...deps.env.REVIEW_MODEL_FALLBACKS];
  let lastError: unknown = null;
  for (const model of models) {
    let content: string;
    try {
      ({ content } = await deps.openrouter.complete({
        key,
        model,
        messages: [
          { role: "system", content: system },
          { role: "user", content: user },
        ],
      }));
    } catch (e) {
      lastError = e;
      continue;
    }
    const asked = new Set(request.questions.map((q) => q.kind));
    return { ok: true, answers: parseStudyAnswers(content, asked) };
  }
  throw lastError ?? new OpenRouterError(0, "complete", "no models configured");
}

/// Parse and validate the model's output. Pure and exported so the hostile
/// cases are unit-testable without a provider.
///
/// Per-answer validation, per the contract's own doc: one invalid answer
/// rejects THAT answer, not the call. Also enforced here: only kinds that
/// were asked come back (a model that volunteers quotes nobody asked for is
/// answering a different question), and at most one answer per kind (the
/// first valid one wins).
export function parseStudyAnswers(
  content: string,
  askedKinds: Set<string>,
): StudyAnswer[] {
  // Models fence JSON in markdown no matter how firmly told not to; stripping
  // fences is transport hygiene, not repair — the JSON inside is untouched.
  const bare = content
    .replace(/^\s*```(?:json)?\s*/i, "")
    .replace(/\s*```\s*$/, "");

  let parsed: unknown;
  try {
    parsed = JSON.parse(bare);
  } catch {
    return [];
  }

  const raw = Array.isArray(parsed)
    ? parsed
    : (parsed as { answers?: unknown } | null)?.answers;
  if (!Array.isArray(raw)) return [];

  const answers: StudyAnswer[] = [];
  const seen = new Set<string>();
  for (const candidate of raw) {
    const result = studyAnswer.safeParse(candidate);
    if (!result.success) continue;
    if (!askedKinds.has(result.data.kind)) continue;
    if (seen.has(result.data.kind)) continue;
    seen.add(result.data.kind);
    answers.push(result.data);
  }
  return answers;
}

// ---------------------------------------------------------------------------
// The prompt
// ---------------------------------------------------------------------------

/// `server/prompts/`, a sibling of `certs/` for the same reason: `tsc` copies
/// no assets into dist/, and certs already proved the ship-it-beside-src
/// pattern — dist/study.js resolves `../prompts` to the same place
/// src/study.ts does. The file is versioned like the app's frozen review
/// prompts: classify-v1 is never edited once a report has shipped from it;
/// wording changes are classify-v2.
const PROMPTS_DIR = join(dirname(fileURLToPath(import.meta.url)), "..", "prompts");

let cachedPrompt: string | null = null;

async function classifyPrompt(): Promise<string> {
  if (cachedPrompt == null) {
    cachedPrompt = await readFile(join(PROMPTS_DIR, "classify-v1.txt"), "utf8");
  }
  return cachedPrompt;
}
