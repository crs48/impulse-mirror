import { serve } from "@hono/node-server";
import { Hono } from "hono";
import cron from "node-cron";
import { sql } from "drizzle-orm";
import { z } from "zod";
import { makeLogger } from "./log.js";
import { loadEnv } from "./env.js";
import { makeAppleVerifier } from "./apple.js";
import { makeOpenRouterClient, OpenRouterError } from "./openrouter.js";
import { makeDb, makeLedger } from "./db.js";
import {
  applyNotification, freshDelinquents, issueKey, issuePilotKey, pruneLapsed,
  recordReceipt, sweepDeliveries, RECEIPT_ERROR_CODE, RECEIPT_OUTCOMES,
  RECEIPT_RETENTION_WEEKS, type Deps,
} from "./desk.js";
import { makeCorpus, payloadSchema } from "./corpus.js";
import { generateStudy, provisionStudy } from "./study.js";
import { studyQuestionRequest } from "./contracts/study.js";
import { makeRateLimiter } from "./ratelimit.js";
import { captureMessage, sentry } from "@sentry/hono/node";

/// The entitlement desk (0044). Verifies subscription proofs and mints capped
/// weekly keys; review content flows device → OpenRouter directly and never
/// touches this server. Logs carry nothing beyond `originalTransactionId`.
///
/// 0063 added one more thing it knows: **whether** each week's review was
/// written — three words and an error code, never a syllable of the review
/// itself. That is the difference between a desk that can see an install *try*
/// and one that can answer "did everybody who paid get their review".

const env = loadEnv();
const log = makeLogger();

const db = makeDb(env.DATABASE_URL);
const ledger = makeLedger(db);
const deps: Deps = {
  apple: await makeAppleVerifier({ environment: env.APPLE_ENVIRONMENT,
                                  bundleId: env.BUNDLE_ID,
                                  appAppleId: env.APP_APPLE_ID }),
  openrouter: makeOpenRouterClient(env.OPENROUTER_MANAGEMENT_KEY,
                                   env.OPENROUTER_WORKSPACE_ID),
  ledger,
  env,
};

const corpus = makeCorpus(db);
// 0052 — 20 contributions per caller per hour. A legitimate client sends ONE per
// week, so this is orders of magnitude above honest use and still bounds a flood.
const corpusLimiter = makeRateLimiter({ limit: 20, windowMs: 60 * 60 * 1000 });
let corpusAccepted = 0;
let corpusRejected = 0;

/// The client address, for rate limiting only — hashed with a per-boot salt inside
/// the limiter and never logged. Behind Railway's proxy the socket address is the
/// proxy, so the leftmost `x-forwarded-for` hop is the real caller.
function clientIp(req: Request, forwardedFor: string | undefined): string | undefined {
  const hop = forwardedFor?.split(",")[0]?.trim();
  if (hop) return hop;
  // Node's server exposes the socket address on the raw request in Hono's adapter;
  // absent it, everyone shares one bucket, which fails closed rather than open.
  return (req as unknown as { socket?: { remoteAddress?: string } }).socket
    ?.remoteAddress;
}

let issuedToday = 0;
// 0061 — the paid route's own split, for the same reason the pilot has one:
// renewals are the weekly heartbeat (how many subscribers are still alive),
// first issues are growth. One counter conflating them tells you neither.
let entitledFirstIssuesToday = 0;
let entitledRenewalsToday = 0;
async function alert(message: string) {
  log.warn({ alert: message });
  if (!env.ALERT_WEBHOOK) return;
  await fetch(env.ALERT_WEBHOOK, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ content: `[impulse-mirror desk] ${message}` }),
  }).catch((e) => log.error({ err: String(e) }, "alert webhook failed"));
}

const app = new Hono();

// 0052 — Sentry. Registered before any route so it wraps all of them. The SDK is
// configured in src/instrument.ts, which `--import` loads before this module; the
// middleware itself only decides *which* errors to report.
//
// The default already skips 3xx/4xx, which is what we want: a malformed
// /v1/contribute body is a 400 we log and move on from, not an incident. Stated
// explicitly because "why isn't my 400 in Sentry" is otherwise a puzzling hour.
app.use(sentry(app, { shouldHandleError: (err) => statusOf(err) >= 500 }));

function statusOf(error: unknown): number {
  const status = (error as { status?: number } | null)?.status;
  return typeof status === "number" ? status : 500;
}

const keyBody = z.object({ jws: z.string().min(1) });

app.get("/healthz", async (c) => {
  try {
    await db.execute(sql`select 1`);
    return c.json({ ok: true });
  } catch (e) {
    log.error({ err: String(e) }, "healthz db ping failed");
    return c.json({ ok: false }, 503);
  }
});

app.get("/v1/config", (c) =>
  c.json({ model: env.REVIEW_MODEL, promptVersion: env.PROMPT_VERSION }),
);

// POST /v1/key and its explicit /v1/rotate alias share the same logic:
// issueKey always rotates any prior key, so a second call IS a rotation.
for (const path of ["/v1/key", "/v1/rotate"]) {
  app.post(path, async (c) => {
    const parsed = keyBody.safeParse(await c.req.json().catch(() => null));
    if (!parsed.success) return c.json({ error: "bad_request" }, 400);

    // Same upstream mapping as the pilot route (0061). A provisioning failure
    // is OpenRouter's, not ours, and a bare 500 tells an operator nothing —
    // while a paying subscriber getting a 500 for our provider's bad minute is
    // the one place that distinction has money attached to it.
    let result: Awaited<ReturnType<typeof issueKey>>;
    try {
      result = await issueKey(deps, parsed.data.jws);
    } catch (e) {
      if (e instanceof OpenRouterError) {
        log.error({ orStatus: e.status, op: e.operation, body: e.body.slice(0, 300) },
          "entitled key minting failed upstream");
        return c.json({ error: "upstream_unavailable", orStatus: e.status }, 503);
      }
      throw e;
    }

    if (!result.ok) {
      // 0061 — the weekly rule, distinguished from "not entitled". A 403 tells
      // the client nobody has paid; a 429 tells it the key it already holds is
      // the key for this week, which is a completely different instruction.
      if (result.reason === "already_issued_this_week") {
        return c.json({ error: result.reason }, 429);
      }
      return c.json({ error: result.reason }, 403);
    }

    issuedToday += 1;
    if (result.renewal) entitledRenewalsToday += 1;
    else entitledFirstIssuesToday += 1;
    if (issuedToday === env.ISSUANCE_ALERT_THRESHOLD) {
      await alert(`issuance velocity crossed ${env.ISSUANCE_ALERT_THRESHOLD}/day`);
    }
    // Nothing identifying in the line: `renewal` and the expiry, no
    // `originalTransactionId` beyond what the audit trail already holds, and
    // never the JWS — which is the credential `log.ts` redacts and
    // `verify-paid-loop.sh` greps for.
    log.info({ renewal: result.renewal, expiresAt: result.expiresAt.toISOString() },
      "entitled key issued");
    if (env.OPENROUTER_WORKSPACE_ID && result.workspaceId
        && result.workspaceId !== env.OPENROUTER_WORKSPACE_ID) {
      await alert(
        `key landed in workspace ${result.workspaceId}, expected ${env.OPENROUTER_WORKSPACE_ID}`,
      );
    }
    // 0061 — `models` and `expiresAt` join the paid grant, matching the pilot's
    // shape exactly. `model` stays for clients that predate them.
    return c.json({
      key: result.key,
      model: result.model,
      models: result.models,
      expiresAt: result.expiresAt.toISOString(),
    });
  });
}

// POST /v1/pilot-key — the payment-free grant (0053).
//
// Absent, not refusing, when `PILOT_MODE` is off: a 404 means the route is not
// there, which is what we want an unauthenticated minting endpoint to look like
// from the outside once the pilot ends.
//
// `pilotId` is an opaque uuid the app mints into its own Keychain. It is an
// identifier — that is the point, it is how one-per-week is counted — and it is
// the ONLY thing this handler logs. Never the token, never the minted key.
const pilotBody = z.object({ pilotId: z.string().uuid() });
// Thirty an hour per caller — a DB-load brake, NOT the minting bound.
//
// This started at 5 and that was the wrong number for the wrong job. The
// limiter counts *requests*, including the ones that mint nothing: a device
// politely re-asking gets `already_issued_this_week`, and at 5/hour those
// refusals locked the caller out of even asking. It also locked us out of the
// live validation this route exists for, which is how the mistake surfaced.
//
// What actually bounds cost is `PILOT_DAILY_CAP` (global) and the
// one-key-per-pilot-per-week rule, both of which sit downstream of a real mint.
// So this is left loose enough that honest retries never trip it, and tight
// enough that nobody walks through uuids at speed.
const pilotLimiter = makeRateLimiter({ limit: 30, windowMs: 60 * 60 * 1000 });
// The global daily ceiling. The per-IP limiter bounds one caller and says
// nothing about many, which for an optionally-unauthenticated route is the case
// that matters. Reset by the same daily cron that clears `issuedToday`.
let pilotIssuedToday = 0;
// 0056 — split out of `pilotIssuedToday`, which after weekly rotation is
// dominated by renewals. The two numbers answer different questions: renewals
// are the weekly heartbeat (how many installs are still alive), first issues are
// growth. One counter conflating them tells you neither.
let pilotFirstIssuesToday = 0;
let pilotRenewalsToday = 0;

app.post("/v1/pilot-key", async (c) => {
  if (!env.PILOT_MODE) return c.json({ error: "not_found" }, 404);
  // Enforced only when configured — see the PILOT_TOKEN note in env.ts for why
  // a missing token is not a boot failure.
  if (env.PILOT_TOKEN != null && c.req.header("x-pilot-token") !== env.PILOT_TOKEN) {
    return c.json({ error: "forbidden" }, 403);
  }
  if (!pilotLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    return c.json({ error: "rate_limited" }, 429);
  }
  if (pilotIssuedToday >= env.PILOT_DAILY_CAP) {
    // Checked before the body parse and before any OpenRouter call, so a flood
    // that reaches the cap costs us nothing further. Alerted once, on the
    // crossing, rather than on every subsequent refusal.
    if (pilotIssuedToday === env.PILOT_DAILY_CAP) {
      pilotIssuedToday += 1;
      await alert(`pilot daily cap (${env.PILOT_DAILY_CAP}) reached — refusing further pilot keys today`);
    }
    return c.json({ error: "daily_cap_reached" }, 429);
  }

  const parsed = pilotBody.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: "bad_request" }, 400);

  // A provisioning failure is upstream's, not a bug in us, and a bare 500 tells
  // an operator nothing. Catching it here turns "Internal Server Error" into a
  // status they can act on: 401 = bad management key, 402/403 = account problem
  // (balance, provisioning not enabled), 429 = their rate limit.
  let result: Awaited<ReturnType<typeof issuePilotKey>>;
  try {
    result = await issuePilotKey(deps, parsed.data.pilotId);
  } catch (e) {
    if (e instanceof OpenRouterError) {
      // The provider's body goes to the log, never to the caller.
      log.error({ orStatus: e.status, op: e.operation, body: e.body.slice(0, 300) },
        "pilot key minting failed upstream");
      return c.json({ error: "upstream_unavailable", orStatus: e.status }, 503);
    }
    throw e;   // anything else is ours — let Sentry see it
  }

  if (!result.ok) {
    if (result.reason === "already_issued_this_week") {
      return c.json({ error: result.reason }, 429);
    }
    return c.json({ error: result.reason }, 403);
  }

  // Counted only on a real mint. A 429 from the weekly rule is not an issuance
  // and must not consume the day's budget, or a device retrying politely would
  // spend the cap on keys it never received.
  issuedToday += 1;
  pilotIssuedToday += 1;
  if (result.renewal) pilotRenewalsToday += 1;
  else pilotFirstIssuesToday += 1;
  log.info(
    {
      pilot: parsed.data.pilotId,
      renewal: result.renewal,
      expiresAt: result.expiresAt.toISOString(),
      workspace: result.workspaceId ?? "unverified",
    },
    "pilot key issued",
  );
  // Where it *actually* landed, not where we asked. A silently-ignored
  // workspace_id looks like a perfectly successful mint, which is how the first
  // batch ended up in the default workspace unnoticed.
  if (env.OPENROUTER_WORKSPACE_ID && result.workspaceId
      && result.workspaceId !== env.OPENROUTER_WORKSPACE_ID) {
    await alert(
      `key landed in workspace ${result.workspaceId}, expected ${env.OPENROUTER_WORKSPACE_ID}`,
    );
  }
  // 0056 — `models` and `expiresAt` join the grant. `model` stays for clients
  // that predate them: an older build ignores the new fields and keeps working,
  // which matters because the whole point of a ten-day key is that upgrades
  // happen while old builds are still renewing.
  return c.json({
    key: result.key,
    model: result.model,
    models: result.models,
    expiresAt: result.expiresAt.toISOString(),
  });
});

// POST /v1/study/provision — the purchase-time handshake for week-study
// consumables (0079 finding 1, WP4).
//
// The app posts the transaction's `jwsRepresentation` at PURCHASE time, before
// `finish()` — a consumable never appears in `currentEntitlements`, so this is
// the one moment the proof is reliably in hand. The desk verifies the
// signature and product id, records the transaction in the study ledger, and
// answers with the study credit. Idempotent per transaction id: the same JWS
// again gets the same credit — that replay is the crash-recovery and
// reinstall path, not a bug.
//
// Same logging discipline as /v1/key: transaction id and tier, never the JWS.
const studyProvisionBody = z.object({ jws: z.string().min(1) }).strict();
const studyLimiter = makeRateLimiter({ limit: 30, windowMs: 60 * 60 * 1000 });
let studyProvisionsToday = 0;
let studyGeneratesToday = 0;

app.post("/v1/study/provision", async (c) => {
  if (!studyLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    return c.json({ error: "rate_limited" }, 429);
  }
  const parsed = studyProvisionBody.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: "bad_request" }, 400);

  const result = await provisionStudy(deps, parsed.data.jws);
  if (!result.ok) return c.json({ error: result.reason }, 403);

  studyProvisionsToday += 1;
  log.info(
    { txn: result.transactionId, tier: result.tier, replay: result.replay },
    "study provisioned",
  );
  return c.json({
    credit: result.credit,
    tier: result.tier,
    transactionId: result.transactionId,
  });
});

// POST /v1/study/generate — the one section-question model call per study
// (0080 finding 3, WP4). The credential is the study credit the provision
// route issued; the request is the frozen wire contract, validated by the
// same zod schemas the sync test pins against Packs/taxonomy.json. Answers
// are ids into data the device already holds — each validated independently,
// an invalid answer omitted rather than repaired (see study.ts).
const studyGenerateBody = z
  .object({ credit: z.string().min(1), request: studyQuestionRequest })
  .strict();

app.post("/v1/study/generate", async (c) => {
  if (!studyLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    return c.json({ error: "rate_limited" }, 429);
  }
  // Reflections travel in this body, so the cap-before-parse rule from the
  // corpus route applies: an unauthenticated-ish route must not be a way to
  // make us allocate. 512 KiB clears a dense week's reflections many times
  // over. NOTHING from this body is ever logged — the reflections are the
  // user's own words, which is precisely what this desk exists never to see
  // at rest.
  const raw = await c.req.text().catch(() => null);
  if (raw == null || raw.length > 524_288) return c.json({ error: "bad_request" }, 400);
  let json: unknown;
  try {
    json = JSON.parse(raw);
  } catch {
    return c.json({ error: "bad_request" }, 400);
  }
  const parsed = studyGenerateBody.safeParse(json);
  if (!parsed.success) return c.json({ error: "bad_request" }, 400);

  let result: Awaited<ReturnType<typeof generateStudy>>;
  try {
    result = await generateStudy(deps, parsed.data.credit, parsed.data.request);
  } catch (e) {
    if (e instanceof OpenRouterError) {
      log.error({ orStatus: e.status, op: e.operation },
        "study generate failed upstream");
      return c.json({ error: "upstream_unavailable", orStatus: e.status }, 503);
    }
    throw e;
  }

  if (!result.ok) {
    // `unconfigured` is ours (no inference key deployed) — a 503 the client
    // may retry later. The other two are refusals of this credit.
    if (result.reason === "unconfigured") {
      return c.json({ error: result.reason }, 503);
    }
    if (result.reason === "exhausted") {
      return c.json({ error: result.reason }, 429);
    }
    return c.json({ error: result.reason }, 403);
  }

  studyGeneratesToday += 1;
  // The count of validated answers and nothing else: no reflection text, no
  // ids, nothing that could reconstruct a word of the week.
  log.info({ answers: result.answers.length }, "study generated");
  return c.json({ schema: 1, answers: result.answers });
});

// POST /v1/receipt — the finish ping (0063).
//
// The desk has always been able to see that an install *woke up and tried*
// (`entitlements.issued_at` moves on every renewal). It has never been able to
// see what happened next: success told nobody, and a failure reached Sentry
// with every identifier scrubbed off it. So "somebody paid us and got nothing"
// was not a question this server could answer, which is the whole reason this
// route exists.
//
// It carries a closed vocabulary and a week key and nothing else. There is no
// field here for what the review said, and the CHECK constraints in migration
// 0006 mean a client bug cannot invent one.
//
// The credential is the one the key route already takes — a JWS if this install
// pays, a pilot id if it does not — so no new identifier is minted for this.
const receiptBody = z
  .object({
    week: z.string().regex(/^\d{4}-\d{2}-\d{2}(-\d{2})?$/),
    outcome: z.enum(RECEIPT_OUTCOMES),
    errorCode: z.string().regex(RECEIPT_ERROR_CODE).nullish(),
    jws: z.string().min(1).optional(),
    pilotId: z.string().uuid().optional(),
  })
  .strict()
  // Exactly one credential. Both would be a client that cannot tell whether it
  // is paying, which is a bug worth a 400 rather than a guess.
  .refine((b) => (b.jws == null) !== (b.pilotId == null),
    { message: "exactly one of jws or pilotId" });

// A receipt per settled week is one request per install per week; the pilot
// route's own limiter is the precedent for the ceiling, and this is looser than
// nothing and far tighter than a flood.
const receiptLimiter = makeRateLimiter({ limit: 30, windowMs: 60 * 60 * 1000 });
let receiptsToday = 0;

app.post("/v1/receipt", async (c) => {
  if (!receiptLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    return c.json({ error: "rate_limited" }, 429);
  }
  const parsed = receiptBody.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: "bad_request" }, 400);

  const { week, outcome, errorCode, jws, pilotId } = parsed.data;
  const result = await recordReceipt(deps, { jws, pilotId },
                                     { week, outcome, errorCode });
  if (!result.ok) return c.json({ error: result.reason }, 403);

  receiptsToday += 1;
  // The id, the week and the outcome — the same three things the ledger holds.
  // Never the JWS: `log.ts` redacts the name, and the boot line's
  // `pilotTokenConfigured` trick is the precedent for why the name matters.
  log.info({ id: result.originalTransactionId, week, outcome, errorCode },
    "review receipt");
  return c.json({ ok: true }, 202);
});

// POST /v1/contribute — the anonymous weekly research tally (0052).
//
// Unauthenticated by design: requiring a credential would mean issuing one, and an
// issued credential is an identifier. The consequences are accepted deliberately —
// the corpus is publicly writable, so the real defences are the closed-vocabulary
// CHECK constraints, the k-anonymity publish gate, and the rate limiter below.
//
// This handler logs NOTHING about the request. No IP, no user agent, no body — not
// even on error, where a careless `log.error({ body })` would undo the entire
// design. Only counters and the parse outcome.
app.post("/v1/contribute", async (c) => {
  if (!corpusLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    corpusRejected += 1;
    return c.json({ error: "rate_limited" }, 429);
  }

  // Cap the body before parsing: an unauthenticated route should not be a way to
  // make us allocate. 256 KiB is ~100x a legitimate 2000-cell payload.
  const raw = await c.req.text().catch(() => null);
  if (raw == null || raw.length > 262_144) return c.json({ error: "bad_request" }, 400);

  let json: unknown;
  try {
    json = JSON.parse(raw);
  } catch {
    return c.json({ error: "bad_request" }, 400);
  }

  const parsed = payloadSchema.safeParse(json);
  if (!parsed.success) {
    // The issue *paths* are safe (they name fields, not values); the messages
    // could echo a rejected value, so only paths are logged.
    log.info({ paths: parsed.error.issues.map((i) => i.path.join(".")) },
      "contribution rejected");
    return c.json({ error: "bad_request" }, 400);
  }

  try {
    await corpus.record(parsed.data);
    corpusAccepted += 1;
    return c.json({ ok: true }, 202);
  } catch (e) {
    log.error({ err: String(e) }, "contribution insert failed");
    return c.json({ error: "unavailable" }, 503);
  }
});

// POST /v1/apple-notifications — App Store Server Notifications V2 (0061).
//
// Apple POSTs `{ signedPayload }` here when a subscription ends, is refunded,
// or is revoked. Without it, a cancellation reaches us only via the daily prune
// on a seven-day grace, against a key that lives ten days regardless — up to
// ~17 days of generation after cancelling.
//
// Unauthenticated by URL, authenticated by SIGNATURE: the same
// `SignedDataVerifier` the key route uses, so a forged cancellation cannot clear
// a paying subscriber's key. That is the whole security model, and it is why the
// verify happens before anything is read out of the body.
//
// Always 200 on a payload we verified, even when we did nothing with it. Apple
// retries non-2xx for hours, and "this is not a subscription we know about" is
// a settled answer, not a transient failure.
app.post("/v1/apple-notifications", async (c) => {
  const body = await c.req.json().catch(() => null);
  const signed = (body as { signedPayload?: unknown } | null)?.signedPayload;
  if (typeof signed !== "string") return c.json({ error: "bad_request" }, 400);

  const decoded = await deps.apple.verifyNotification(signed);
  if (!decoded) {
    // Not logged with the payload. A rejected notification is either Apple's
    // key rotation or somebody probing, and neither is worth storing a blob for.
    log.warn("apple notification failed verification");
    return c.json({ error: "unauthorized" }, 401);
  }

  const type = decoded.notificationType ?? "";
  // The transaction the notification is about. Present on everything except
  // TEST, which is exactly what makes `requestTestNotification` safe to fire at
  // a production URL as a health check.
  const originalTransactionId =
    decoded.data?.signedTransactionInfo
      ? (await deps.apple.verify(decoded.data.signedTransactionInfo))?.originalTransactionId
      : undefined;

  let outcome: Awaited<ReturnType<typeof applyNotification>>;
  try {
    outcome = await applyNotification(deps, type, originalTransactionId ?? undefined);
  } catch (e) {
    if (e instanceof OpenRouterError) {
      // Apple retries a 503, which is what we want: the key is still live and
      // the subscription is still over.
      log.error({ orStatus: e.status, op: e.operation }, "notification cleanup failed upstream");
      return c.json({ error: "upstream_unavailable" }, 503);
    }
    throw e;
  }

  // Type and outcome only — never the payload, which carries Apple's own
  // identifiers and a full transaction.
  log.info({ type, subtype: decoded.subtype ?? null, outcome }, "apple notification");
  return c.json({ ok: true });
});

app.post("/internal/prune", async (c) => {
  if (c.req.header("x-internal-token") !== env.INTERNAL_TOKEN) {
    return c.json({ error: "forbidden" }, 403);
  }
  const pruned = await pruneLapsed(deps);
  log.info({ pruned }, "manual prune");
  return c.json({ pruned });
});

// Daily prune + summary at 05:00 UTC. In-process cron avoids a second service;
// the desk is always-on (Railway does not idle it).
cron.schedule(
  "0 5 * * *",
  async () => {
    const pruned = await pruneLapsed(deps).catch((e) => {
      log.error({ err: String(e) }, "daily prune failed");
      return 0;
    });
    // 0063 — the delinquency sweep, and the receipt retention that keeps its
    // table operational rather than archival. Both are `.catch`ed like the
    // prune above: a sweep that throws must not cost us the daily summary,
    // which is the line an operator actually reads.
    const delivery = await sweepDeliveries(deps).catch((e) => {
      log.error({ err: String(e) }, "delivery sweep failed");
      return null;
    });
    const receiptsPruned = await ledger
      .pruneReceipts(new Date(), RECEIPT_RETENTION_WEEKS)
      .catch((e) => {
        log.error({ err: String(e) }, "receipt prune failed");
        return 0;
      });
    if (delivery) await reportDelivery(delivery);
    // 0053 — `pilotMode` rides along in the daily summary on purpose. The one
    // way this flag hurts is by being left on and forgotten, so it appears every
    // day in the line someone already reads.
    // 0061 — `appleEnv` rides along beside `pilotMode`, and for exactly the same
    // reason: the one way `LocalTesting` hurts is by being left on and
    // forgotten, so it appears every day in the line someone already reads.
    log.info({ issuedToday, entitledFirstIssuesToday, entitledRenewalsToday,
               pilotIssuedToday, pilotFirstIssuesToday,
               pilotRenewalsToday, pruned, corpusAccepted,
               corpusRejected, receiptsToday, receiptsPruned,
               // WP4 — the study routes' day, in the line someone already
               // reads. Provisions are purchases; generates are model calls.
               studyProvisionsToday, studyGeneratesToday,
               // 0063 — the three delivery buckets, in the line someone
               // already reads. `settled` alone would look healthy while
               // every one of them said `failed`, so the failed count rides
               // beside it.
               settled: delivery?.settled, settledFailed: delivery?.settledFailed,
               startedNotFinished: delivery?.startedNotFinished,
               missingStart: delivery?.missingStart,
               deliveryAdvisory: delivery?.advisory,
               pilotMode: env.PILOT_MODE,
               appleEnv: env.APPLE_ENVIRONMENT }, "daily summary");
    issuedToday = 0;
    entitledFirstIssuesToday = 0;
    entitledRenewalsToday = 0;
    pilotIssuedToday = 0;
    pilotFirstIssuesToday = 0;
    pilotRenewalsToday = 0;
    corpusAccepted = 0;
    corpusRejected = 0;
    receiptsToday = 0;
    studyProvisionsToday = 0;
    studyGeneratesToday = 0;
  },
  { timezone: "UTC" },
);

/// Raise the delinquency alert, if there is one (0063).
///
/// Split out of the cron body because *when not to alert* is the hard half.
/// Two suppressions, both from the dead-man's-switch literature:
///
///  - **Advisory sweeps never alert.** While every live row is a pilot id, a
///    silent install is a reinstall, not a lost customer, and paging on churn
///    teaches an operator to ignore the alert before it ever means anything.
///  - **Only newly-delinquent ids alert.** An uninstalled-but-still-paying
///    subscriber is delinquent every single day, forever. Without this the
///    alert is a daily reminder of a fact nobody can act on — which is
///    precisely how an alert channel dies.
const reportedDelinquent = new Set<string>();

async function reportDelivery(sweep: Awaited<ReturnType<typeof sweepDeliveries>>) {
  // Both suppressions live in `freshDelinquents`, in desk.ts, where a test can
  // reach them — "it alerts once, not every day" is a claim worth checking
  // rather than asserting.
  const fresh = freshDelinquents(sweep, reportedDelinquent);
  if (fresh.length === 0) return;

  // `started_not_finished` is ours and `missing_start` is the user's phone, so
  // they are counted separately in the message even though both are delinquent.
  const started = fresh.filter((d) => d.bucket === "started_not_finished");
  // The ids go to the alert webhook and the log — our own operator channels,
  // which already carry `original_transaction_id` on every mint. They do NOT go
  // to Sentry: `instrument.ts` says in so many words that the opaque Apple id
  // "has no business in Sentry", so the third party gets the shape of the
  // problem and we keep the part that names a subscriber.
  await alert(
    `${fresh.length} subscriber(s) newly without a review this week — ` +
    `${started.length} renewed a key and never reported back (ours), ` +
    `${fresh.length - started.length} never woke. ` +
    `ids: ${fresh.map((d) => d.id).join(", ")}`,
  );
  captureMessage(
    `weekly review delivery: ${sweep.startedNotFinished} started-not-finished, ` +
    `${sweep.missingStart} missing-start, ${sweep.settledFailed} settled-failed`,
    // A warning, not an error: `started_not_finished` is worth a look on Monday
    // and is not worth waking anybody, which is the same call
    // `target.open_failed` gets on the client.
    "warning",
  );
}

/// Is `OPENROUTER_MANAGEMENT_KEY` a key OpenRouter accepts? (0053)
///
/// `env.ts` only checks the variable is non-empty, so the `.env.example`
/// placeholder passes boot and the desk looks perfectly healthy —  `/healthz` is
/// green, every route answers — right up until the first mint returns 401. That
/// is a long way to travel for a wrong credential, and it is how the pilot's
/// first live attempt was spent.
///
/// Deliberately not a boot *failure*: an already-keyed device still generates
/// its review without us, and refusing to start over a third party's bad minute
/// would take down `/healthz` and the corpus route for no gain. Log and carry on.
/// Does `OPENROUTER_WORKSPACE_ID` name a workspace this key can see?
///
/// A wrong-but-well-formed uuid is the failure worth catching here: key creation
/// would either fail or quietly land somewhere unintended, and "which workspace
/// are these keys in" is not a question you want to answer by hunting through a
/// dashboard later. Unset is fine and says so — that is OpenRouter's default
/// workspace, which is a choice, just not usually the one you want.
async function checkWorkspace() {
  if (!env.OPENROUTER_WORKSPACE_ID) {
    return log.warn("OPENROUTER_WORKSPACE_ID unset — keys mint into the default workspace");
  }
  try {
    const all = await deps.openrouter.workspaces();
    const match = all.find((w) => w.id === env.OPENROUTER_WORKSPACE_ID);
    if (match) {
      log.info({ workspace: match.name }, "keys will be minted in this workspace");
    } else {
      await alert(
        `OPENROUTER_WORKSPACE_ID does not match any visible workspace (saw ${all.length})`,
      );
    }
  } catch (e) {
    // Non-fatal, like the key probe: a workspace we cannot confirm is still a
    // workspace OpenRouter may well accept.
    log.warn({ err: String(e) }, "workspace check failed");
  }
}

async function checkManagementKey() {
  const { ok, status } = await deps.openrouter.probe();
  if (ok) {
    log.info({ status }, "openrouter management key accepted");
    return checkWorkspace();   // only meaningful once the key is known good
  }
  if (status === 401 || status === 403) {
    // Two booleans, no key material. They name the two mistakes that produce an
    // indistinguishable 401:
    //
    //  - `looksLikeInferenceKey` — an `sk-or-v1-…` key from the API-keys page
    //    instead of a management key from openrouter.ai/settings/management-keys.
    //    Inference keys cannot call /api/v1/keys at all. This is the likely one:
    //    the two pages look alike and only one of them is the right page.
    //  - `hadSurroundingWhitespace` — a pasted trailing newline. `env.ts` now
    //    trims, so this reports a fixed problem rather than a live one, which
    //    still beats wondering.
    const raw = process.env.OPENROUTER_MANAGEMENT_KEY ?? "";
    log.error(
      {
        status,
        looksLikeInferenceKey: raw.trim().startsWith("sk-or-v1-"),
        hadSurroundingWhitespace: raw !== raw.trim(),
      },
      "openrouter rejected the management key",
    );
    await alert(`OpenRouter rejected the management key (${status}) — no key can be minted until it is fixed`);
  } else {
    log.warn({ status }, "openrouter management key probe inconclusive");
  }
}

serve({ fetch: app.fetch, port: env.PORT }, (info) =>
  log.info(
    {
      port: info.port,
      appleEnv: env.APPLE_ENVIRONMENT,
      // 0053 — the pilot's state, in the first line of every boot. `pilotToken:
      // false` with `pilotMode: true` is the open-behind-a-rate-limiter posture;
      // it is legible here rather than something you deduce from a 200.
      pilotMode: env.PILOT_MODE,
      // Named `…Configured`, not `pilotToken`: `log.ts` redacts the latter by
      // name, which would strip this boolean along with any real secret.
      pilotTokenConfigured: env.PILOT_TOKEN != null,
      // 0061 — legible in the first line, beside the other flag whose only
      // failure mode is being forgotten. `appleEnv` was already here; this
      // boolean is the one that says the signature check is off, in a word
      // rather than by knowing what the enum value implies.
      appleSignatureVerification: env.APPLE_ENVIRONMENT !== "LocalTesting",
    },
    "desk listening",
  ),
);

// 0061 — and once more, loudly. A desk that is not verifying Apple's signature
// should say so in a line nobody can mistake for routine configuration.
if (env.APPLE_ENVIRONMENT === "LocalTesting") {
  log.warn(
    "APPLE_ENVIRONMENT=LocalTesting — Apple signature verification is OFF. "
    + "This is the paid-loop harness's mode and must never be a deployed one.",
  );
}

// After `serve`, not before: the probe is a network round trip and the desk
// should be answering `/healthz` while it runs. Floating on purpose — nothing
// downstream waits on the result, it only has to reach the log.
void checkManagementKey();

export { app };
