import { describe, expect, it, vi } from "vitest";
import type { JWSTransactionDecodedPayload } from "@apple/app-store-server-library";
import { issueKey, pruneLapsed, type Deps } from "../src/desk.js";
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
function makeFakes(seed: Record<string, { keyHash: string | null; expiresAt: Date }> = {}) {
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
      rows.set(r.originalTransactionId, { ...rows.get(r.originalTransactionId), ...r });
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
