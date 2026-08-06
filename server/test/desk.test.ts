import { describe, expect, it, vi } from "vitest";
import type { JWSTransactionDecodedPayload } from "@apple/app-store-server-library";
import {
  applyNotification,
  issueKey,
  issuePilotKey,
  pruneLapsed,
  KEY_LIFE_DAYS,
  REISSUE_AFTER_DAYS,
  type Deps,
} from "../src/desk.js";
import { OpenRouterError } from "../src/openrouter.js";
import type { Env } from "../src/env.js";

/// Desk logic with fakes (0044): no network, no Postgres. Proves verify →
/// rotate → mint → ledger → audit and the prune path.

const env: Env = {
  DATABASE_URL: "postgres://x/y",
  OPENROUTER_MANAGEMENT_KEY: "sk-or-mgmt",
  APPLE_ENVIRONMENT: "Sandbox",
  BUNDLE_ID: "app.attentionmirror.app",
  PRODUCT_ID: "app.attentionmirror.app.pro.monthly",
  REVIEW_MODEL: "google/gemini-3.1-flash-lite",
  REVIEW_MODEL_FALLBACKS: ["google/gemini-3.1-flash"],
  PROMPT_VERSION: "v5",
  WEEKLY_LIMIT_USD: 0.05,
  INTERNAL_TOKEN: "tok",
  ISSUANCE_ALERT_THRESHOLD: 200,
  PORT: 3000,
  PILOT_MODE: true,
  PILOT_DAILY_CAP: 300,
};

const NOW = new Date("2026-07-24T00:00:00Z");
const future = NOW.getTime() + 30 * 86_400_000;

function txn(overrides: Partial<JWSTransactionDecodedPayload> = {}) {
  return {
    originalTransactionId: "otx-1",
    productId: env.PRODUCT_ID,
    expiresDate: future,
    ...overrides,
  } as JWSTransactionDecodedPayload;
}

/// In-memory ledger + spy-able OpenRouter, matching the real interfaces.
function makeFakes(
  seed: Record<string, { keyHash: string | null; expiresAt: Date; issuedAt?: Date }> = {},
) {
  const rows = new Map(
    Object.entries(seed).map(([id, v]) => [
      id,
      { originalTransactionId: id, productId: env.PRODUCT_ID, issuedAt: NOW, updatedAt: NOW, ...v },
    ]),
  );
  const audits: { kind: string; id: string }[] = [];
  let mintCount = 0;

  const ledger = {
    find: async (id: string) => rows.get(id) ?? null,
    upsert: async (r: any) => {
      // Mirrors the real `makeLedger.upsert`, which moves `issued_at` on every
      // mint (0053). The pilot's weekly rule reads that column, so a fake that
      // left it pinned would make these tests pass against broken behaviour.
      rows.set(r.originalTransactionId, {
        ...rows.get(r.originalTransactionId),
        ...r,
        issuedAt: NOW,
        updatedAt: NOW,
      });
    },
    clearKey: async (id: string) => {
      const r = rows.get(id);
      if (r) r.keyHash = null;
    },
    lapsedWithKey: async (now: Date, graceDays: number) => {
      const cutoff = new Date(now.getTime() - graceDays * 86_400_000);
      return [...rows.values()].filter((r) => r.expiresAt < cutoff && r.keyHash != null);
    },
    audit: async (kind: string, id: string) => {
      audits.push({ kind, id });
    },
  } as unknown as Deps["ledger"];

  const deleted: string[] = [];
  const openrouter = {
    createKey: vi.fn(async ({ name }: { name: string }) => {
      mintCount += 1;
      return { key: `sk-or-live-${mintCount}`, hash: `hash-${name}-${mintCount}` };
    }),
    deleteKey: vi.fn(async (hash: string) => {
      deleted.push(hash);
    }),
    // Never called by the desk logic — it is the boot-time management-key check
    // — but present so `satisfies` keeps meaning something.
    probe: vi.fn(async () => ({ ok: true, status: 200 })),
    workspaces: vi.fn(async () => [{ id: "ws-1", name: "attention-mirror" }]),
  } satisfies Deps["openrouter"];

  return { ledger, openrouter, audits, deleted, rows };
}

function deps(fakes: ReturnType<typeof makeFakes>, verify: () => Promise<JWSTransactionDecodedPayload | null>): Deps {
  // `verifyNotification` is unused by the desk logic under test (the route
  // decodes and hands `applyNotification` a plain id), but the fake implements
  // the whole interface so a future test that reaches for it gets null rather
  // than a TypeError.
  return { apple: { verify, verifyNotification: async () => null },
           openrouter: fakes.openrouter, ledger: fakes.ledger, env, now: () => NOW };
}

describe("issueKey", () => {
  /// The five properties 0061 back-ported from the pilot path. Each one was a
  /// real difference between the two routes, and each was invisible because
  /// `/v1/key` had never issued anything: the app had no StoreKit.
  const keyExpiry = new Date(NOW.getTime() + KEY_LIFE_DAYS * 86_400_000);

  it("mints a capped, ten-day key and returns the whole grant", async () => {
    const f = makeFakes();
    const res = await issueKey(deps(f, async () => txn()), "jws");
    expect(res).toEqual({
      ok: true,
      key: "sk-or-live-1",
      model: env.REVIEW_MODEL,
      models: [env.REVIEW_MODEL, "google/gemini-3.1-flash"],
      expiresAt: keyExpiry,
      renewal: false,
      workspaceId: undefined,
    });
    // 0061 (1) — the expiry reaches the PROVIDER. A desk-enforced expiry would
    // not survive this desk being down, which is exactly when it matters; and
    // before this the paid route minted keys that never died at all.
    expect(f.openrouter.createKey).toHaveBeenCalledWith({
      name: "am-otx-1",
      limitUsd: 0.05,
      expiresAt: keyExpiry,
    });
    expect(f.audits).toContainEqual({ kind: "issued", id: "otx-1" });
    expect(f.rows.get("otx-1")?.keyHash).toBe("hash-am-otx-1-1");
  });

  it("stores the SUBSCRIPTION's expiry in the ledger, not the key's", async () => {
    // 0061 (2) — the two expiries are different questions. `pruneLapsed` reads
    // this column to answer "is this person still paying"; the key's own ten-day
    // life answers "when does this credential die". Conflating them would make
    // the prune fire on every healthy subscriber a week after issuance.
    const f = makeFakes();
    await issueKey(deps(f, async () => txn()), "jws");
    expect(f.rows.get("otx-1")?.expiresAt).toEqual(new Date(future));
    expect(f.rows.get("otx-1")?.expiresAt).not.toEqual(keyExpiry);
  });

  it("refuses a second key inside seven days and mints nothing", async () => {
    // 0061 (3) — the weekly rule. The client's renewal window is three days
    // wide, so without this every wake inside it mints another key.
    const f = makeFakes({
      "otx-1": { keyHash: "hash-1", expiresAt: new Date(future),
                 issuedAt: new Date(NOW.getTime() - 3 * 86_400_000) },
    });
    const res = await issueKey(deps(f, async () => txn()), "jws");
    expect(res).toEqual({ ok: false, reason: "already_issued_this_week" });
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
    // Not audited: the rule working is not a refusal worth a row, and one per
    // polite retry would bury the events that matter.
    expect(f.audits).toHaveLength(0);
  });

  it("renews past seven days WITHOUT deleting the prior key", async () => {
    // 0061 (4) — the three-day overlap, the whole reason the old key survives.
    // Deleting it here would strand a device that renews successfully and then
    // fails to persist the new key — a locked-device Keychain write — with no
    // working key and a desk that now refuses to mint for a week.
    const f = makeFakes({
      "otx-1": { keyHash: "old-hash", expiresAt: new Date(future),
                 issuedAt: new Date(NOW.getTime() - 8 * 86_400_000) },
    });
    const res = await issueKey(deps(f, async () => txn()), "jws");
    expect(res.ok).toBe(true);
    expect(res.ok && res.renewal).toBe(true);
    expect(f.deleted).toEqual([]);
    expect(f.audits).toContainEqual({ kind: "rotated", id: "otx-1" });
    // One row, not two: `issued_at` is the heartbeat, not a new subscription.
    expect(f.rows.size).toBe(1);
  });

  it("refuses an expired subscription and mints nothing", async () => {
    const f = makeFakes();
    const expired = txn({ expiresDate: NOW.getTime() - 86_400_000 });
    const res = await issueKey(deps(f, async () => expired), "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
    expect(f.audits).toContainEqual({ kind: "refused", id: "otx-1" });
  });

  it("refuses a different product id", async () => {
    const f = makeFakes();
    const wrong = txn({ productId: "com.someone.else" });
    const res = await issueKey(deps(f, async () => wrong), "jws");
    expect(res.ok).toBe(false);
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
  });

  it("refuses a garbage token (verify returns null) with no audit", async () => {
    const f = makeFakes();
    const res = await issueKey(deps(f, async () => null), "garbage");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
    expect(f.audits).toHaveLength(0);
  });
});

/// 0061 — what `APPLE_ENVIRONMENT=LocalTesting` does and does not relax.
///
/// The bypass is the **signature**, and nothing else. These tests exist because
/// "the harness can buy" and "the harness can buy anything" are one careless
/// change apart, and the second one would make `verify-paid-loop.sh` a test of
/// nothing at all.
///
/// The verifier is a fake here — a `LocalTesting` verifier's whole behaviour is
/// that it decodes without checking a signature, which is what a fake already
/// does. What is under test is that `issueKey`'s own gate still runs on the
/// decoded payload, and that gate does not consult the environment.
describe("issueKey under LocalTesting", () => {
  const localEnv: Env = { ...env, APPLE_ENVIRONMENT: "LocalTesting" };
  const localDeps = (
    f: ReturnType<typeof makeFakes>,
    verify: () => Promise<JWSTransactionDecodedPayload | null>,
  ): Deps => ({ ...deps(f, verify), env: localEnv });

  it("still refuses a wrong product id", async () => {
    const f = makeFakes();
    const res = await issueKey(localDeps(f, async () => txn({ productId: "com.someone.else" })), "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
  });

  it("still refuses a lapsed expiresDate", async () => {
    const f = makeFakes();
    const lapsed = txn({ expiresDate: NOW.getTime() - 86_400_000 });
    const res = await issueKey(localDeps(f, async () => lapsed), "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
  });

  it("mints for a valid transaction, which is the point of the mode", async () => {
    const f = makeFakes();
    const res = await issueKey(localDeps(f, async () => txn()), "jws");
    expect(res.ok).toBe(true);
  });
});

/// The payment-free grant (0053). The properties worth pinning are the ones an
/// operator would otherwise discover from a spend graph: the flag really gates,
/// the weekly rule really counts, and a pilot row is distinguishable from a
/// subscription by primary key.
describe("issuePilotKey", () => {
  const PILOT = "3f8b1c2e-0d4a-4f1b-9c7e-2a5d6b8e0f31";
  const rowId = `pilot:${PILOT}`;

  it("mints a capped, ten-day key under a pilot: id with product_id 'pilot'", async () => {
    const f = makeFakes();
    const res = await issuePilotKey(deps(f, async () => txn()), PILOT);
    const expiresAt = new Date(NOW.getTime() + KEY_LIFE_DAYS * 86_400_000);
    expect(res).toEqual({
      ok: true,
      key: "sk-or-live-1",
      model: env.REVIEW_MODEL,
      models: [env.REVIEW_MODEL, "google/gemini-3.1-flash"],
      expiresAt,
      renewal: false,
      workspaceId: undefined,
    });
    // 0056 — the expiry reaches the provider. Desk-enforced expiry would not
    // survive this desk being down, which is exactly when it matters.
    expect(f.openrouter.createKey).toHaveBeenCalledWith({
      name: rowId,
      limitUsd: 0.05,
      expiresAt,
    });

    const row = f.rows.get(rowId);
    expect(row?.productId).toBe("pilot");
    expect(row?.keyHash).toBe(`hash-${rowId}-1`);
    // The key's own expiry, so the prune cron reconciles a week after the
    // provider already stopped honouring it.
    expect(row?.expiresAt.getTime()).toBe(expiresAt.getTime());
    expect(f.audits).toContainEqual({ kind: "issued", id: rowId });
  });

  it("is disabled — and mints nothing — when PILOT_MODE is off", async () => {
    const f = makeFakes();
    const d = { ...deps(f, async () => txn()), env: { ...env, PILOT_MODE: false } };
    const res = await issuePilotKey(d, PILOT);
    expect(res).toEqual({ ok: false, reason: "disabled" });
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
    expect(f.audits).toHaveLength(0);
  });

  it("refuses a second key inside the same week without touching the first", async () => {
    const f = makeFakes({
      [rowId]: {
        keyHash: "live-hash",
        expiresAt: new Date(future),
        issuedAt: new Date(NOW.getTime() - 3 * 86_400_000),
      },
    });
    const res = await issuePilotKey(deps(f, async () => txn()), PILOT);
    expect(res).toEqual({ ok: false, reason: "already_issued_this_week" });
    expect(f.openrouter.createKey).not.toHaveBeenCalled();
    // The key the device is already holding must survive the refusal.
    expect(f.deleted).toEqual([]);
    expect(f.rows.get(rowId)?.keyHash).toBe("live-hash");
  });

  /// 0056 — the renewal, and the overlap that makes it safe. The old key is
  /// deliberately LEFT ALIVE: the provider expires it three days from now, and
  /// deleting it here would strand a device that renews successfully but fails
  /// to persist the new key (a locked-device Keychain write) with no working key
  /// and a desk that refuses to mint for a week.
  it("renews once the week has passed WITHOUT deleting the key in flight", async () => {
    const f = makeFakes({
      [rowId]: {
        keyHash: "old-hash",
        expiresAt: new Date(future),
        issuedAt: new Date(NOW.getTime() - 8 * 86_400_000),
      },
    });
    const res = await issuePilotKey(deps(f, async () => txn()), PILOT);
    expect(res).toMatchObject({ ok: true, renewal: true });
    expect(f.deleted).toEqual([]);
    expect(f.audits).toContainEqual({ kind: "rotated", id: rowId });
    expect(f.rows.get(rowId)?.issuedAt).toEqual(NOW);
  });

  /// The overlap arithmetic, pinned. Ten-day keys against a seven-day re-issue
  /// rule is what gives a device three days to survive an unreachable desk;
  /// moving either number silently shrinks that window to nothing.
  it("leaves a three-day overlap between renewal eligibility and expiry", () => {
    expect(KEY_LIFE_DAYS - REISSUE_AFTER_DAYS).toBe(3);
  });

  it("refuses the day before the week is up, and mints the day after", async () => {
    const at = (days: number) =>
      makeFakes({
        [rowId]: {
          keyHash: "old-hash",
          expiresAt: new Date(future),
          issuedAt: new Date(NOW.getTime() - days * 86_400_000),
        },
      });
    const early = at(6.9);
    expect(await issuePilotKey(deps(early, async () => txn()), PILOT))
      .toEqual({ ok: false, reason: "already_issued_this_week" });
    const due = at(7.1);
    expect(await issuePilotKey(deps(due, async () => txn()), PILOT))
      .toMatchObject({ ok: true, renewal: true });
  });

  it("keeps pilots separate from each other", async () => {
    const other = "9a1e4d7c-3b2f-4e6a-8d0c-1f5b7e9a2c48";
    const f = makeFakes({
      [rowId]: { keyHash: "h", expiresAt: new Date(future), issuedAt: NOW },
    });
    const res = await issuePilotKey(deps(f, async () => txn()), other);
    expect(res).toMatchObject({ ok: true, renewal: false });
    expect(f.rows.get(`pilot:${other}`)?.keyHash).toBe(`hash-pilot:${other}-1`);
  });

  /// A provisioning failure must propagate as a typed error carrying the
  /// provider's status, not collapse into an anonymous throw. The first live
  /// mint returned a bare 500 and there was no way to tell a bad management key
  /// from an empty account without dashboard access; `OpenRouterError.status` is
  /// what the route turns into an actionable 503.
  it("propagates an OpenRouterError with the upstream status", async () => {
    const f = makeFakes();
    f.openrouter.createKey = vi.fn(async () => {
      throw new OpenRouterError(402, "createKey", "insufficient credits");
    });
    await expect(issuePilotKey(deps(f, async () => txn()), PILOT))
      .rejects.toMatchObject({ status: 402, operation: "createKey" });
    // Nothing was written: a failed mint must not leave a ledger row claiming a
    // key exists, or the weekly rule would refuse the retry.
    expect(f.rows.get(rowId)).toBeUndefined();
    expect(f.audits).toHaveLength(0);
  });

  /// Placement is reported from the read-back, not echoed from the request.
  /// OpenRouter accepts an ignored `workspace_id` with a normal 200, so a mint
  /// that lands in the default workspace is indistinguishable from a correct one
  /// unless something actually looks — which is how the first batch went astray.
  it("reports where the key actually landed, not where it was asked to go", async () => {
    const f = makeFakes();
    f.openrouter.createKey = vi.fn(async () => ({
      key: "sk-or-live-x",
      hash: "hash-x",
      workspaceId: "the-default-workspace",   // NOT what was configured
    }));
    const res = await issuePilotKey(deps(f, async () => txn()), PILOT);
    expect(res).toMatchObject({ ok: true, workspaceId: "the-default-workspace" });
  });

  it("never verifies a JWS — the pilot path does not consult Apple at all", async () => {
    const f = makeFakes();
    const verify = vi.fn(async () => txn());
    await issuePilotKey(deps(f, verify), PILOT);
    expect(verify).not.toHaveBeenCalled();
  });
});

describe("pruneLapsed", () => {
  it("deletes keys and forgets rows lapsed past the grace window", async () => {
    const longAgo = new Date(NOW.getTime() - 30 * 86_400_000);
    const f = makeFakes({
      lapsed: { keyHash: "lapsed-hash", expiresAt: longAgo },
      current: { keyHash: "current-hash", expiresAt: new Date(future) },
    });
    const pruned = await pruneLapsed(deps(f, async () => txn()), 7);
    expect(pruned).toBe(1);
    expect(f.deleted).toEqual(["lapsed-hash"]);
    expect(f.rows.get("lapsed")?.keyHash).toBeNull();
    expect(f.rows.get("current")?.keyHash).toBe("current-hash");
    expect(f.audits).toContainEqual({ kind: "pruned", id: "lapsed" });
  });

  it("leaves a recently-lapsed subscription inside the grace window alone", async () => {
    const twoDaysAgo = new Date(NOW.getTime() - 2 * 86_400_000);
    const f = makeFakes({ recent: { keyHash: "h", expiresAt: twoDaysAgo } });
    const pruned = await pruneLapsed(deps(f, async () => txn()), 7);
    expect(pruned).toBe(0);
    expect(f.deleted).toEqual([]);
  });
});

/// App Store Server Notifications V2 (0061) — the path that turns a
/// cancellation from a seventeen-day wait into a minute.
///
/// Without this handler, a cancellation reaches the desk only through
/// `pruneLapsed`'s daily sweep on a seven-day grace, against a key that lives
/// ten days regardless. The arithmetic, not the intent, is what made a
/// cancelled subscriber able to keep generating: 7 + 10.
describe("applyNotification", () => {
  const ID = "otx-1";
  const seeded = () => makeFakes({ [ID]: { keyHash: "live-hash", expiresAt: new Date(future) } });

  it("clears the key on every terminal notification", async () => {
    for (const type of ["EXPIRED", "REFUND", "REVOKE", "GRACE_PERIOD_EXPIRED"]) {
      const f = seeded();
      const outcome = await applyNotification(deps(f, async () => txn()), type, ID);
      expect(outcome, type).toBe("cleared");
      expect(f.deleted, type).toEqual(["live-hash"]);
      expect(f.rows.get(ID)?.keyHash, type).toBeNull();
      expect(f.audits, type).toContainEqual({ kind: "pruned", id: ID });
    }
  });

  /// The important half. A renewal must NOT clear the key — the subscriber is
  /// paying, and a handler that acted on everything would revoke a paying user's
  /// access on the day they renewed.
  it("ignores everything else, including renewals", async () => {
    for (const type of ["DID_RENEW", "SUBSCRIBED", "DID_CHANGE_RENEWAL_PREF",
                        "PRICE_INCREASE", "TEST"]) {
      const f = seeded();
      const outcome = await applyNotification(deps(f, async () => txn()), type, ID);
      expect(outcome, type).toBe("ignored");
      expect(f.deleted, type).toEqual([]);
      expect(f.rows.get(ID)?.keyHash, type).toBe("live-hash");
    }
  });

  /// A TEST notification carries no transaction, which is exactly what makes
  /// `requestTestNotification` safe to fire at a production URL as a health
  /// check: there is nothing for it to act on.
  it("ignores a terminal notification with no transaction", async () => {
    const f = seeded();
    expect(await applyNotification(deps(f, async () => txn()), "EXPIRED", undefined))
      .toBe("ignored");
    expect(f.deleted).toEqual([]);
  });

  it("reports an unknown subscription rather than throwing", async () => {
    const f = makeFakes();
    expect(await applyNotification(deps(f, async () => txn()), "EXPIRED", "otx-unknown"))
      .toBe("unknown_subscription");
    expect(f.audits).toHaveLength(0);
  });

  /// Idempotent: Apple retries, and a second delivery of the same EXPIRED must
  /// not fail. The row survives with a null key, so this is `cleared` again with
  /// nothing to delete.
  it("is idempotent under Apple's retries", async () => {
    const f = seeded();
    const d = deps(f, async () => txn());
    await applyNotification(d, "EXPIRED", ID);
    const second = await applyNotification(d, "EXPIRED", ID);
    expect(second).toBe("cleared");
    expect(f.deleted).toEqual(["live-hash"]);   // deleted once, not twice
  });
});
