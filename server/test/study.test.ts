import { describe, expect, it, vi } from "vitest";
import type { JWSTransactionDecodedPayload } from "@apple/app-store-server-library";
import {
  STUDY_GENERATION_CAP,
  generateStudy,
  parseStudyAnswers,
  provisionStudy,
  tierFor,
} from "../src/study.js";
import { studyQuestionRequest } from "../src/contracts/study.js";
import { OpenRouterError } from "../src/openrouter.js";
import type { Deps } from "../src/desk.js";
import type { Env } from "../src/env.js";

/// The study desk with fakes (WP4): no network, no Postgres. Proves the
/// purchase-time provision (verify → ledger → credit, idempotent per
/// transaction), the tier recording, and the generate route's one guarantee —
/// answers are validated independently against the frozen contracts, and an
/// invalid answer is omitted, never passed through.

const FIRST = "com.impulsemirror.app.study.first";
const REPEAT = "com.impulsemirror.app.study.repeat";

const env: Env = {
  DATABASE_URL: "postgres://x/y",
  OPENROUTER_MANAGEMENT_KEY: "sk-or-mgmt",
  APPLE_ENVIRONMENT: "Sandbox",
  BUNDLE_ID: "com.impulsemirror.app",
  PRODUCT_IDS: ["com.impulsemirror.app.pro.monthly",
                "com.impulsemirror.app.pro.yearly"],
  STUDY_PRODUCT_IDS: [FIRST, REPEAT],
  STUDY_INFERENCE_KEY: "sk-or-v1-study",
  REVIEW_MODEL: "google/gemini-3.1-flash-lite",
  REVIEW_MODEL_FALLBACKS: ["google/gemini-3.1-flash"],
  PROMPT_VERSION: "v5",
  WEEKLY_LIMIT_USD: 0.05,
  INTERNAL_TOKEN: "tok",
  ISSUANCE_ALERT_THRESHOLD: 200,
  PORT: 3000,
  PILOT_MODE: false,
  PILOT_DAILY_CAP: 300,
};

const NOW = new Date("2026-08-26T00:00:00Z");

function consumable(overrides: Partial<JWSTransactionDecodedPayload> = {}) {
  return {
    transactionId: "txn-1",
    originalTransactionId: "txn-1",
    productId: FIRST,
    type: "Consumable",
    ...overrides,
  } as JWSTransactionDecodedPayload;
}

/// In-memory study ledger + spy-able completer, matching the real interfaces.
/// Insert-if-absent semantics mirror `makeLedger.insertStudy` exactly — a fake
/// that overwrote on replay would let an idempotency bug pass.
function makeFakes() {
  const rows = new Map<string, {
    transactionId: string; productId: string; tier: string;
    credit: string; generations: number; issuedAt: Date;
  }>();

  const ledger = {
    findStudy: async (id: string) => rows.get(id) ?? null,
    insertStudy: async (row: {
      transactionId: string; productId: string; tier: string; credit: string;
    }) => {
      if (!rows.has(row.transactionId)) {
        rows.set(row.transactionId, { ...row, generations: 0, issuedAt: NOW });
      }
      return rows.get(row.transactionId)!;
    },
    findStudyByCredit: async (credit: string) =>
      [...rows.values()].find((r) => r.credit === credit) ?? null,
    bumpStudyGenerations: async (id: string) => {
      const row = rows.get(id);
      if (!row) return 0;
      row.generations += 1;
      return row.generations;
    },
  } as unknown as Deps["ledger"];

  const complete = vi.fn(async (_opts: {
    key: string; model: string;
    messages: { role: "system" | "user"; content: string }[];
  }) => ({ content: "{}" }));

  const openrouter = {
    createKey: vi.fn(async () => ({ key: "sk", hash: "h" })),
    deleteKey: vi.fn(async () => {}),
    complete,
    probe: vi.fn(async () => ({ ok: true, status: 200 })),
    workspaces: vi.fn(async () => []),
  } satisfies Deps["openrouter"];

  return { rows, ledger, openrouter, complete };
}

function deps(
  fakes: ReturnType<typeof makeFakes>,
  verify: () => Promise<JWSTransactionDecodedPayload | null>,
  envOverride: Env = env,
): Deps {
  return {
    apple: { verify, verifyNotification: async () => null },
    openrouter: fakes.openrouter,
    ledger: fakes.ledger,
    env: envOverride,
    now: () => NOW,
  };
}

const RID = "00000000-0000-4000-8a00-000000000001";

function request(kinds: ("classify" | "piles" | "quotes")[]) {
  return studyQuestionRequest.parse({
    schema: 1,
    family: "social_feed",
    questions: kinds.map((kind) => ({
      kind,
      reflections: [{ id: RID, text: "kettle's on and I still opened it" }],
    })),
  });
}

const validClassify = {
  kind: "classify",
  assignments: [{ reflection_id: RID, cluster_id: "gap" }],
};
const validPiles = {
  kind: "piles",
  piles: [{
    id: "kettle",
    parent_cluster_id: "gap",
    name: "kettle's on",
    reflection_ids: [RID, "00000000-0000-4000-8a00-000000000002"],
  }],
};

// ---------------------------------------------------------------------------
// Provision
// ---------------------------------------------------------------------------

describe("provisionStudy", () => {
  it("mints a credit for a first-tier purchase and records the tier", async () => {
    const f = makeFakes();
    const res = await provisionStudy(deps(f, async () => consumable()), "jws");

    expect(res.ok).toBe(true);
    if (!res.ok) return;
    expect(res.tier).toBe("first");
    expect(res.replay).toBe(false);
    expect(res.transactionId).toBe("txn-1");
    expect(res.credit.length).toBeGreaterThanOrEqual(24);

    const row = f.rows.get("txn-1")!;
    expect(row.productId).toBe(FIRST);
    expect(row.tier).toBe("first");
    expect(row.credit).toBe(res.credit);
  });

  it("records the repeat tier for the repeat product", async () => {
    const f = makeFakes();
    const res = await provisionStudy(
      deps(f, async () => consumable({ productId: REPEAT, transactionId: "txn-2" })),
      "jws");
    expect(res).toMatchObject({ ok: true, tier: "repeat" });
    expect(f.rows.get("txn-2")?.tier).toBe("repeat");
  });

  /// The idempotency contract, which is also the recovery path: a device that
  /// crashed before persisting (or reinstalled) re-presents the same JWS and
  /// must get the SAME credit back — one purchase, one study, one row.
  it("returns the same credit for the same transaction, and keeps one row", async () => {
    const f = makeFakes();
    const d = deps(f, async () => consumable());

    const first = await provisionStudy(d, "jws");
    const again = await provisionStudy(d, "jws");

    expect(first.ok && again.ok).toBe(true);
    if (!first.ok || !again.ok) return;
    expect(again.credit).toBe(first.credit);
    expect(again.replay).toBe(true);
    expect(f.rows.size).toBe(1);
  });

  it("converges two racing provisions of one transaction on one credit", async () => {
    const f = makeFakes();
    const d = deps(f, async () => consumable());
    const [a, b] = await Promise.all([
      provisionStudy(d, "jws"),
      provisionStudy(d, "jws"),
    ]);
    expect(a.ok && b.ok).toBe(true);
    if (!a.ok || !b.ok) return;
    expect(a.credit).toBe(b.credit);
    expect(f.rows.size).toBe(1);
  });

  /// The subscription products are deliberately NOT study products: the two
  /// lists are separate in env.ts, so a pro subscription's JWS buys no study.
  it("refuses the subscription products", async () => {
    const f = makeFakes();
    const res = await provisionStudy(
      deps(f, async () => consumable({ productId: "com.impulsemirror.app.pro.monthly" })),
      "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
    expect(f.rows.size).toBe(0);
  });

  it("refuses an unknown product", async () => {
    const f = makeFakes();
    const res = await provisionStudy(
      deps(f, async () => consumable({ productId: "com.someone.else.study.first" })),
      "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
    expect(f.rows.size).toBe(0);
  });

  it("refuses a garbage token (verify returns null)", async () => {
    const f = makeFakes();
    const res = await provisionStudy(deps(f, async () => null), "garbage");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
  });

  it("refuses a transaction with no transaction id", async () => {
    const f = makeFakes();
    const res = await provisionStudy(
      deps(f, async () => consumable({ transactionId: undefined })),
      "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
  });

  it("refuses everything when no study products are configured", async () => {
    // The predates-the-studies desk: STUDY_PRODUCT_IDS defaults empty, and an
    // empty list must refuse rather than accept everything.
    const f = makeFakes();
    const bare = { ...env, STUDY_PRODUCT_IDS: [] };
    const res = await provisionStudy(deps(f, async () => consumable(), bare), "jws");
    expect(res).toEqual({ ok: false, reason: "not_entitled" });
  });

  it("derives tiers from the product id suffix", () => {
    expect(tierFor(FIRST)).toBe("first");
    expect(tierFor(REPEAT)).toBe("repeat");
    // Anything unsuffixed sells at the cheaper representation.
    expect(tierFor("com.impulsemirror.app.study.week")).toBe("repeat");
  });
});

// ---------------------------------------------------------------------------
// Answer validation — the hostile-model gauntlet
// ---------------------------------------------------------------------------

describe("parseStudyAnswers", () => {
  const all = new Set(["classify", "piles", "quotes"]);
  const wrap = (answers: unknown[]) => JSON.stringify({ answers });

  it("keeps a valid answer and drops the invalid one beside it", () => {
    const hostile = {
      kind: "classify",
      assignments: [{ reflection_id: RID, cluster_id: "brand_new_cluster" }],
    };
    const answers = parseStudyAnswers(wrap([hostile, validPiles]), all);
    expect(answers).toHaveLength(1);
    expect(answers[0]?.kind).toBe("piles");
  });

  it("rejects an unknown cluster id", () => {
    const hostile = {
      kind: "classify",
      assignments: [{ reflection_id: RID, cluster_id: "midnight_correspondent" }],
    };
    expect(parseStudyAnswers(wrap([hostile]), all)).toEqual([]);
  });

  it("rejects four top quotes", () => {
    const hostile = {
      kind: "quotes",
      top: [RID, RID, RID, RID],
      per_cluster: {},
    };
    expect(parseStudyAnswers(wrap([hostile]), all)).toEqual([]);
  });

  it("rejects text where ids belong", () => {
    const hostile = {
      kind: "quotes",
      top: ["her trip looks better than my whole year"],
      per_cluster: {},
    };
    expect(parseStudyAnswers(wrap([hostile]), all)).toEqual([]);
  });

  it("rejects a pile parented on unclassified", () => {
    const hostile = {
      kind: "piles",
      piles: [{
        id: "p", parent_cluster_id: "unclassified", name: "x",
        reflection_ids: [RID, RID],
      }],
    };
    expect(parseStudyAnswers(wrap([hostile]), all)).toEqual([]);
  });

  it("returns nothing for prose, malformed JSON, or the wrong shape", () => {
    expect(parseStudyAnswers("Here are your clusters! ...", all)).toEqual([]);
    expect(parseStudyAnswers("{\"answers\": {", all)).toEqual([]);
    expect(parseStudyAnswers("{\"answers\": \"gap\"}", all)).toEqual([]);
  });

  it("strips a markdown fence but repairs nothing inside it", () => {
    const fenced = "```json\n" + wrap([validClassify]) + "\n```";
    expect(parseStudyAnswers(fenced, all)).toHaveLength(1);
  });

  it("drops answers to questions nobody asked", () => {
    const answers = parseStudyAnswers(
      wrap([validClassify, validPiles]), new Set(["classify"]));
    expect(answers.map((a) => a.kind)).toEqual(["classify"]);
  });

  it("keeps the first valid answer per kind, not the last", () => {
    const second = {
      kind: "classify",
      assignments: [{ reflection_id: RID, cluster_id: "avoid" }],
    };
    const answers = parseStudyAnswers(wrap([validClassify, second]), all);
    expect(answers).toHaveLength(1);
    expect(answers[0]).toMatchObject({
      assignments: [{ cluster_id: "gap" }],
    });
  });
});

// ---------------------------------------------------------------------------
// Generate
// ---------------------------------------------------------------------------

describe("generateStudy", () => {
  /// Seed one provisioned study and return its credit.
  async function provisioned(f: ReturnType<typeof makeFakes>) {
    const res = await provisionStudy(deps(f, async () => consumable()), "jws");
    if (!res.ok) throw new Error("seed failed");
    return res.credit;
  }

  it("returns only the validated answers, never the hostile ones", async () => {
    const f = makeFakes();
    const credit = await provisioned(f);
    const hostileQuotes = {
      kind: "quotes",
      top: ["free text where an id belongs"],
      per_cluster: {},
    };
    f.complete.mockResolvedValueOnce({
      content: JSON.stringify({ answers: [validClassify, hostileQuotes] }),
    });

    const res = await generateStudy(deps(f, async () => null), credit,
                                    request(["classify", "quotes"]));

    expect(res.ok).toBe(true);
    if (!res.ok) return;
    expect(res.answers.map((a) => a.kind)).toEqual(["classify"]);
    // ...and the call went out with the study key and the primary model.
    expect(f.complete).toHaveBeenCalledOnce();
    const opts = f.complete.mock.calls[0]![0];
    expect(opts.key).toBe("sk-or-v1-study");
    expect(opts.model).toBe(env.REVIEW_MODEL);
    // The reflections travel in the user message; the system prompt is the
    // versioned file, which never embeds user text.
    expect(opts.messages[0]?.role).toBe("system");
    expect(opts.messages[1]?.content).toContain("kettle's on");
  });

  it("refuses an unknown credit without calling the model", async () => {
    const f = makeFakes();
    await provisioned(f);
    const res = await generateStudy(deps(f, async () => null),
                                    "not-a-credit", request(["classify"]));
    expect(res).toEqual({ ok: false, reason: "unknown_credit" });
    expect(f.complete).not.toHaveBeenCalled();
  });

  it("answers unconfigured when no inference key is deployed", async () => {
    const f = makeFakes();
    const credit = await provisioned(f);
    const bare = { ...env };
    delete (bare as Record<string, unknown>).STUDY_INFERENCE_KEY;
    const res = await generateStudy(deps(f, async () => null, bare as Env),
                                    credit, request(["classify"]));
    expect(res).toEqual({ ok: false, reason: "unconfigured" });
    expect(f.complete).not.toHaveBeenCalled();
  });

  /// A leaked credit is bounded, not a faucet: past the cap the desk stops
  /// paying for inference on it, and the model is never called.
  it("exhausts a credit past the generation cap", async () => {
    const f = makeFakes();
    const credit = await provisioned(f);
    f.rows.get("txn-1")!.generations = STUDY_GENERATION_CAP;

    const res = await generateStudy(deps(f, async () => null),
                                    credit, request(["classify"]));
    expect(res).toEqual({ ok: false, reason: "exhausted" });
    expect(f.complete).not.toHaveBeenCalled();
  });

  it("walks to the fallback model when the primary fails upstream", async () => {
    const f = makeFakes();
    const credit = await provisioned(f);
    f.complete
      .mockRejectedValueOnce(new OpenRouterError(429, "complete", "rate limited"))
      .mockResolvedValueOnce({
        content: JSON.stringify({ answers: [validClassify] }),
      });

    const res = await generateStudy(deps(f, async () => null),
                                    credit, request(["classify"]));
    expect(res).toMatchObject({ ok: true });
    expect(f.complete).toHaveBeenCalledTimes(2);
    expect(f.complete.mock.calls[1]![0].model)
      .toBe(env.REVIEW_MODEL_FALLBACKS[0]);
  });

  it("propagates the upstream error when every model fails", async () => {
    const f = makeFakes();
    const credit = await provisioned(f);
    f.complete.mockRejectedValue(new OpenRouterError(503, "complete", "down"));

    await expect(generateStudy(deps(f, async () => null),
                               credit, request(["classify"])))
      .rejects.toMatchObject({ status: 503, operation: "complete" });
    expect(f.complete).toHaveBeenCalledTimes(2); // primary + one fallback
  });

  it("returns an empty answer set for a model that returned prose", async () => {
    // Parses-but-validates-to-nothing is a FINAL answer, not a retry: the
    // caller may call again (the cap has headroom for that), but the desk
    // never passes prose through and never repairs it.
    const f = makeFakes();
    const credit = await provisioned(f);
    f.complete.mockResolvedValueOnce({ content: "I could not classify these." });

    const res = await generateStudy(deps(f, async () => null),
                                    credit, request(["classify"]));
    expect(res).toEqual({ ok: true, answers: [] });
    expect(f.complete).toHaveBeenCalledOnce();
  });
});
