import { serve } from "@hono/node-server";
import { Hono } from "hono";
import cron from "node-cron";
import { sql } from "drizzle-orm";
import { z } from "zod";
import { makeLogger } from "./log.js";
import { loadEnv } from "./env.js";
import { makeAppleVerifier } from "./apple.js";
import { makeOpenRouterClient } from "./openrouter.js";
import { makeDb, makeLedger } from "./db.js";
import { issueKey, pruneLapsed, type Deps } from "./desk.js";

/// The entitlement desk (0044). Verifies subscription proofs and mints capped
/// weekly keys; review content flows device → OpenRouter directly and never
/// touches this server. Logs carry nothing beyond `originalTransactionId`.

const env = loadEnv();
const log = makeLogger();

const db = makeDb(env.DATABASE_URL);
const ledger = makeLedger(db);
const deps: Deps = {
  apple: await makeAppleVerifier({ environment: env.APPLE_ENVIRONMENT, bundleId: env.BUNDLE_ID }),
  openrouter: makeOpenRouterClient(env.OPENROUTER_MANAGEMENT_KEY),
  ledger,
  env,
};

let issuedToday = 0;
async function alert(message: string) {
  log.warn({ alert: message });
  if (!env.ALERT_WEBHOOK) return;
  await fetch(env.ALERT_WEBHOOK, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ content: `[attention-mirror desk] ${message}` }),
  }).catch((e) => log.error({ err: String(e) }, "alert webhook failed"));
}

const app = new Hono();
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

    const result = await issueKey(deps, parsed.data.jws);
    if (!result.ok) return c.json({ error: result.reason }, 403);

    issuedToday += 1;
    if (issuedToday === env.ISSUANCE_ALERT_THRESHOLD) {
      await alert(`issuance velocity crossed ${env.ISSUANCE_ALERT_THRESHOLD}/day`);
    }
    return c.json({ key: result.key, model: result.model });
  });
}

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
    log.info({ issuedToday, pruned }, "daily summary");
    issuedToday = 0;
  },
  { timezone: "UTC" },
);

serve({ fetch: app.fetch, port: env.PORT }, (info) =>
  log.info({ port: info.port, appleEnv: env.APPLE_ENVIRONMENT }, "desk listening"),
);

export { app };
