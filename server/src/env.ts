import { z } from "zod";

/// An env var that means a boolean. **Not** `z.coerce.boolean()`: that is
/// `Boolean(value)`, so the string "false" coerces to `true` and a deliberate
/// opt-out silently becomes an opt-in. Only the listed words are false.
const envBool = (fallback: boolean) =>
  z
    .string()
    .optional()
    .transform((v) =>
      v == null || v === ""
        ? fallback
        : !["0", "false", "no", "off"].includes(v.trim().toLowerCase()),
    );

/// Fail fast at boot if the environment is misconfigured, rather than at the
/// first request (0044). Every field the desk needs, validated once.
const schema = z.object({
  DATABASE_URL: z.string().url(),
  // Trimmed, because a trailing newline or space pasted into a dashboard field
  // is a 401 that looks exactly like a wrong key, and no amount of staring at
  // the value in the UI reveals it.
  OPENROUTER_MANAGEMENT_KEY: z.string().min(1).transform((s) => s.trim()),
  // Which OpenRouter workspace minted keys belong to. Optional; absent means
  // OpenRouter's *default* workspace, which is why this exists — keys for this
  // product should sit in its own workspace, where its budget, guardrails and
  // usage are scoped and legible rather than mixed into whatever else the
  // account does. A uuid; `GET /api/v1/workspaces` lists them (see README).
  OPENROUTER_WORKSPACE_ID: z.string().uuid().optional(),
  // 0061 — `LocalTesting` makes `SignedDataVerifier` SKIP signature
  // verification, because StoreKit Test signs with a per-machine certificate
  // rather than Apple's chain. That is Apple's own sanctioned mechanism for
  // local testing, and it is nonetheless a **verification bypass**: a desk in
  // this mode accepts any well-formed JWS claiming the right product id.
  //
  // Treated exactly like `PILOT_MODE`, therefore. It appears in the boot line,
  // it appears in the daily summary, `server-ci` asserts no deployed
  // configuration sets it, and `loadEnv` refuses it outright when
  // `NODE_ENV=production` — the one case where a boot failure is the right
  // answer, because a production desk that cannot verify Apple is worse than no
  // desk at all.
  //
  // What it does NOT relax: the product id and expiry checks in `issueKey`. Only
  // the signature is skipped, which is what makes the harness a test of the real
  // gate rather than of a stub standing where the gate should be.
  APPLE_ENVIRONMENT: z.enum(["Sandbox", "Production", "LocalTesting"]),
  BUNDLE_ID: z.string().min(1),
  // The app's numeric App Store id (App Store Connect → App Information →
  // "Apple ID"). Optional here and **required below when the environment is
  // Production**, because that is the only environment Apple's library demands
  // it in — and it demands it at construction, so the failure is a desk that
  // does not boot rather than a request that does not verify (0061).
  APP_APPLE_ID: z.coerce.number().int().positive().optional(),
  // HISTORICAL since WP10: the app sells no subscription — these ids
  // (pro.monthly/pro.yearly) gate only the retired weekly-key route
  // (`/v1/key`), which survives as lab machinery (Pilot Desk, the canary's
  // predecessor). Kept so deployed desks keep booting; the LIVE catalog is
  // STUDY_PRODUCT_IDS below. Comma-separated; `PRODUCT_ID` is the older
  // single-value spelling and still works as a fallback. The resolved list
  // the desk reads is `PRODUCT_IDS`, below the schema. At least one of the
  // two must be set.
  PRODUCT_ID: z.string().min(1).optional(),
  PRODUCT_IDS: z
    .string()
    .default("")
    .transform((s) => s.split(",").map((p) => p.trim()).filter(Boolean)),
  // 0079/0082 (WP4) — the two week-study consumables, comma-separated:
  // `com.impulsemirror.app.study.first` and `com.impulsemirror.app.study.repeat`.
  // A SEPARATE list from PRODUCT_IDS on purpose: `issueKey` checks
  // `expiresDate`, which a consumable does not carry, so a study product in
  // that list would be refused there anyway — and keeping the lists apart
  // means retiring the subscription later is deleting PRODUCT_IDS, not
  // surgery on a shared one. Empty by default so a desk that predates the
  // studies keeps booting; `/v1/study/provision` then refuses everything.
  STUDY_PRODUCT_IDS: z
    .string()
    .default("")
    .transform((s) => s.split(",").map((p) => p.trim()).filter(Boolean)),
  // The desk-side inference credential for `/v1/study/generate` (WP4). In v2
  // the DESK makes the model call — the device never talks to OpenRouter for a
  // study — so this is an ordinary `sk-or-v1-…` inference key (make it a capped
  // one), not the management key above, which cannot do inference at all.
  // Optional: absent means the generate route answers 503 `unconfigured`,
  // which fails soft like PILOT_TOKEN rather than taking down /healthz.
  // Trimmed for the same pasted-newline reason as the management key.
  STUDY_INFERENCE_KEY: z
    .string()
    .min(1)
    .transform((s) => s.trim())
    .optional(),
  REVIEW_MODEL: z.string().min(1),
  // 0056 — models to try after `REVIEW_MODEL`, in order, comma-separated. The
  // grant carries the whole list and the writer walks it, so a retired model id
  // costs at most one renewal cycle instead of an App Store review. Empty by
  // default: one model is a valid configuration, and a fallback nobody chose is
  // a fallback nobody has evaluated.
  REVIEW_MODEL_FALLBACKS: z
    .string()
    .default("")
    .transform((s) => s.split(",").map((m) => m.trim()).filter(Boolean)),
  PROMPT_VERSION: z.string().min(1).default("v5"),
  WEEKLY_LIMIT_USD: z.coerce.number().positive().default(0.05),
  INTERNAL_TOKEN: z.string().min(1),
  ALERT_WEBHOOK: z.string().url().optional(),
  ISSUANCE_ALERT_THRESHOLD: z.coerce.number().int().positive().default(200),
  PORT: z.coerce.number().int().positive().default(3000),
  // 0052 — Sentry, optional. Absent means the desk reports nothing, which is the
  // right default for a fork and for CI. Validated here so a typo fails at boot
  // rather than silently disabling error reporting; the value is *consumed* in
  // src/instrument.ts, which must run before this module (see the --import flag).
  SENTRY_DSN: z.string().url().optional(),

  // 0053 — pilot mode: the payment-free grant at POST /v1/pilot-key.
  //
  // **Default flipped to OFF by 0061**, which is the day 0053 named: "flip it
  // with `PILOT_MODE=false` the day a purchase flow exists". It exists. The
  // reason the default was ON no longer holds either — it was "there is no
  // paywall to bypass", and now there is one, which makes an unauthenticated
  // route minting the same key beside the paid one exactly the revenue hole the
  // gate was built to prevent.
  //
  // **Operational note, and it matters for one renewal cycle.** Installs already
  // in the pilot renew weekly against this route. Turning it off strands them
  // for a week rather than forever — they hold a ten-day key — but the intended
  // sequence is to set `PILOT_MODE=true` explicitly in the Railway variables for
  // one more cycle, watch `pilotRenewalsToday` in the daily summary fall to
  // zero, and then remove the variable and let this default take over.
  PILOT_MODE: envBool(false),
  // Optional, and enforced when present. Not required-when-on, deliberately:
  // `loadEnv` throwing takes the WHOLE desk down (healthz, /v1/key, the corpus),
  // so a missing pilot secret must not be a boot failure. Absent, the route's
  // defences are the rate limiter, the one-key-per-week rule, and OpenRouter's
  // own cap — and `index.ts` says so loudly in the boot line.
  PILOT_TOKEN: z.string().min(16).optional(),
  // A global ceiling on pilot issuance per day, across all callers.
  //
  // The per-IP limiter bounds one caller; it does nothing about many. Without
  // this, an open route's worst case is 5/hour × 24 × WEEKLY_LIMIT_USD per
  // distinct address — which runs past the ~$15/month target inside a week. The
  // OpenRouter balance is still the true world-ceiling; this is the one that
  // stops us discovering the problem *via* the balance.
  //
  // In-process, so it resets on redeploy. Deliberate: a durable counter is a
  // schema and a migration for a temporary route, and a redeploy-shaped hole in
  // a cap whose backstop is a fixed account balance is an acceptable trade.
  //
  // Raised from 50 to 300 for 0056's weekly rotation. The arithmetic changed
  // underneath it: before rotation the desk minted roughly one key per install
  // *ever*, so 50/day was orders of magnitude above honest traffic. With every
  // active install renewing weekly, honest traffic is ~installs/7 per day — 50
  // would start refusing real users at ~350 installs, and it would refuse them
  // with a 429 the app has no way to distinguish from the weekly rule.
  //
  // 300 is ~2,100 installs of headroom. The worst case if an attacker reaches
  // the cap AND drains every key is 300 × WEEKLY_LIMIT_USD per day; the true
  // ceiling remains the account balance with auto-top-up off, exactly as before.
  PILOT_DAILY_CAP: z.coerce.number().int().positive().default(300),
});

export type Env = z.infer<typeof schema>;

export function loadEnv(source: NodeJS.ProcessEnv = process.env): Env {
  const parsed = schema.safeParse(source);
  if (!parsed.success) {
    const issues = parsed.error.issues
      .map((i) => `  ${i.path.join(".")}: ${i.message}`)
      .join("\n");
    throw new Error(`Invalid environment:\n${issues}`);
  }
  // Resolve the product list: `PRODUCT_IDS` wins when set, `PRODUCT_ID` fills
  // it otherwise. Done here rather than in the schema so a desk configured with
  // neither fails with a sentence naming both spellings, not a zod path.
  if (parsed.data.PRODUCT_IDS.length === 0) {
    if (parsed.data.PRODUCT_ID == null) {
      throw new Error(
        "Invalid environment:\n  PRODUCT_IDS: set PRODUCT_IDS "
        + "(comma-separated) or the single-value PRODUCT_ID",
      );
    }
    parsed.data.PRODUCT_IDS = [parsed.data.PRODUCT_ID];
  }
  // 0061 — the one thing worth refusing to boot over. Everything else in this
  // file fails soft on purpose (a missing pilot token must not take down
  // `/healthz`), but a desk that has been told not to check Apple's signature
  // and is also in production is a desk that will hand a capped key to anybody
  // who can shape a JSON object. There is no degraded mode worth keeping there.
  if (parsed.data.APPLE_ENVIRONMENT === "LocalTesting"
      && source.NODE_ENV === "production") {
    throw new Error(
      "Invalid environment:\n  APPLE_ENVIRONMENT: LocalTesting skips Apple "
      + "signature verification and must never be set in production",
    );
  }
  // 0061 — say it here, in this file's own vocabulary, rather than letting
  // `new SignedDataVerifier` throw "appAppleId is required when the environment
  // is Production" from inside a dependency during module initialisation. Same
  // outcome, a message an operator can act on.
  if (parsed.data.APPLE_ENVIRONMENT === "Production" && parsed.data.APP_APPLE_ID == null) {
    throw new Error(
      "Invalid environment:\n  APP_APPLE_ID: required when "
      + "APPLE_ENVIRONMENT=Production (App Store Connect → App Information → Apple ID)",
    );
  }
  return parsed.data;
}
