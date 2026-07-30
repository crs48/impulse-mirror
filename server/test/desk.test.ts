import { describe, expect, it, vi } from "vitest";
import type { JWSTransactionDecodedPayload } from "@apple/app-store-server-library";
import { issueKey, issuePilotKey, pruneLapsed, type Deps } from "../src/desk.js";
import { OpenRouterError } from "../src/openrouter.js";
import type { Env } from "../src/env.js";

/// Desk logic with fakes (0044): no network, no Postgres. Proves verify →
/// rotate → mint → ledger → audit and the prune path.

const env: Env = {
  DATABASE_URL: "postgres://x/y",
  OPENROUTER_MANAGEMENT_KEY: "sk-or-mgmt",
  APPLE_ENVIRONMENT: "Sandbox",
  BUNDLE_ID: "com.attentionmirror.app",
  PRODUCT_ID: "com.attentionmirror.app.pro.monthly",
  REVIEW_MODEL: "google/gemini-3.1-flash-lite",
  PROMPT_VERSION: "v5",
  WEEKLY_LIMIT_USD: 0.05,
  INTERNAL_TOKEN: "tok",
  ISSUANCE_ALERT_THRESHOLD: 200,
  PORT: 3000,
  PILOT_MODE: true,
  PILOT_EXPIRY_DAYS: 90,
  PILOT_DAILY_CAP: 50,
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
  return { apple: { verify }, openrouter: fakes.openrouter, ledger: fakes.ledger, env, now: () => NOW };
}

describe("issueKey", () => {
  it("mints a capped key for a valid, current subscription", async () => {
    const f = makeFakes();
    const res = await issueKey(deps(f, async () => txn()), "jws");
    expect(res).toEqual({ ok: true, key: "sk-or-live-1", model: env.REVIEW_MODEL });
    expect(f.openrouter.createKey).toHaveBeenCalledWith({
      name: "am-otx-1",
      limitUsd: 0.05,
    });
    expect(f.audits).toContainEqual({ kind: "issued", id: "otx-1" });
    expect(f.rows.get("otx-1")?.keyHash).toBe("hash-am-otx-1-1");
  });

  it("rotates: deletes the prior key and audits a rotation", async () => {
    const f = makeFakes({ "otx-1": { keyHash: "old-hash", expiresAt: new Date(future) } });
    const res = await issueKey(deps(f, async () => txn()), "jws");
    expect(res.ok).toBe(true);
    expect(f.deleted).toEqual(["old-hash"]);
    expect(f.audits).toContainEqual({ kind: "rotated", id: "otx-1" });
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

/// The payment-free grant (0053). The properties worth pinning are the ones an
/// operator would otherwise discover from a spend graph: the flag really gates,
/// the weekly rule really counts, and a pilot row is distinguishable from a
/// subscription by primary key.
describe("issuePilotKey", () => {
  const PILOT = "3f8b1c2e-0d4a-4f1b-9c7e-2a5d6b8e0f31";
  const rowId = `pilot:${PILOT}`;

  it("mints a capped key under a pilot: id with product_id 'pilot'", async () => {
    const f = makeFakes();
    const res = await issuePilotKey(deps(f, async () => txn()), PILOT);
    expect(res).toEqual({ ok: true, key: "sk-or-live-1", model: env.REVIEW_MODEL });
    expect(f.openrouter.createKey).toHaveBeenCalledWith({ name: rowId, limitUsd: 0.05 });

    const row = f.rows.get(rowId);
    expect(row?.productId).toBe("pilot");
    expect(row?.keyHash).toBe(`hash-${rowId}-1`);
    // 90 days out, so the existing prune cron reclaims it unattended.
    expect(row?.expiresAt.getTime()).toBe(NOW.getTime() + 90 * 86_400_000);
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

  it("rotates once the week has passed: old key deleted, audit says rotated", async () => {
    const f = makeFakes({
      [rowId]: {
        keyHash: "old-hash",
        expiresAt: new Date(future),
        issuedAt: new Date(NOW.getTime() - 8 * 86_400_000),
      },
    });
    const res = await issuePilotKey(deps(f, async () => txn()), PILOT);
    expect(res.ok).toBe(true);
    expect(f.deleted).toEqual(["old-hash"]);
    expect(f.audits).toContainEqual({ kind: "rotated", id: rowId });
    expect(f.rows.get(rowId)?.issuedAt).toEqual(NOW);
  });

  it("keeps pilots separate from each other", async () => {
    const other = "9a1e4d7c-3b2f-4e6a-8d0c-1f5b7e9a2c48";
    const f = makeFakes({
      [rowId]: { keyHash: "h", expiresAt: new Date(future), issuedAt: NOW },
    });
    const res = await issuePilotKey(deps(f, async () => txn()), other);
    expect(res.ok).toBe(true);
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
