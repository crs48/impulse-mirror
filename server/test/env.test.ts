import { describe, expect, it } from "vitest";
import { loadEnv } from "../src/env.js";

/// 0061 — the gating on `APPLE_ENVIRONMENT=LocalTesting`.
///
/// That value makes `SignedDataVerifier` skip signature verification so a
/// StoreKit Test purchase can be verified by the real `issueKey`. It is a
/// verification bypass, and the whole of its safety is that it cannot survive
/// into a deployed environment. Two mechanisms enforce that — this refusal, and
/// the `server-ci` grep over the committed configuration — because either alone
/// is one careless variable away from silence.

const base = {
  DATABASE_URL: "postgres://user:pw@localhost:5432/db",
  OPENROUTER_MANAGEMENT_KEY: "sk-or-mgmt",
  BUNDLE_ID: "com.impulsemirror.app",
  PRODUCT_ID: "com.impulsemirror.app.pro.monthly",
  REVIEW_MODEL: "z-ai/glm-5.2",
  INTERNAL_TOKEN: "internal",
};

describe("APPLE_ENVIRONMENT", () => {
  it("accepts the two deployed values", () => {
    expect(loadEnv({ ...base, APPLE_ENVIRONMENT: "Sandbox" }).APPLE_ENVIRONMENT)
      .toBe("Sandbox");
    expect(loadEnv({ ...base, APPLE_ENVIRONMENT: "Production",
                    APP_APPLE_ID: "6478210001" }).APPLE_ENVIRONMENT)
      .toBe("Production");
  });

  /// 0061 — the library throws "appAppleId is required when the environment is
  /// Production" from its CONSTRUCTOR, which `index.ts` runs at import time. A
  /// production desk missing this variable would not fail a request; it would
  /// fail to boot, on the deploy that first took real money. Saying so here
  /// turns a dependency's stack trace into a sentence naming the fix.
  it("requires APP_APPLE_ID in Production", () => {
    expect(() => loadEnv({ ...base, APPLE_ENVIRONMENT: "Production" }))
      .toThrow(/APP_APPLE_ID/);
  });

  it("does not require APP_APPLE_ID in Sandbox or LocalTesting", () => {
    expect(() => loadEnv({ ...base, APPLE_ENVIRONMENT: "Sandbox" })).not.toThrow();
    expect(() => loadEnv({ ...base, APPLE_ENVIRONMENT: "LocalTesting" })).not.toThrow();
  });

  it("accepts LocalTesting outside production", () => {
    // The harness's mode. Nothing else in the schema fails soft harder than
    // this one fails loud, so the permissive case is worth pinning too.
    expect(loadEnv({ ...base, APPLE_ENVIRONMENT: "LocalTesting" }).APPLE_ENVIRONMENT)
      .toBe("LocalTesting");
  });

  it("REFUSES to boot with LocalTesting when NODE_ENV=production", () => {
    expect(() =>
      loadEnv({ ...base, APPLE_ENVIRONMENT: "LocalTesting", NODE_ENV: "production" }),
    ).toThrow(/must never be set in production/);
  });

  it("rejects an unknown environment rather than falling back", () => {
    // A typo must not become a default. `Local` is the plausible one, and it
    // would be a silent Production desk if the enum were loose.
    expect(() => loadEnv({ ...base, APPLE_ENVIRONMENT: "Local" })).toThrow();
  });
});

/// Launch runbook 3b — two products, one desk. `PRODUCT_IDS` is the list the
/// desk reads; `PRODUCT_ID` is the pre-yearly spelling and keeps working so
/// neither Railway environment breaks on the deploy that lands this.
describe("PRODUCT_IDS", () => {
  const sandbox = { ...base, APPLE_ENVIRONMENT: "Sandbox" };

  it("parses the comma-separated list, tolerating whitespace", () => {
    expect(loadEnv({
      ...sandbox,
      PRODUCT_IDS: "com.impulsemirror.app.pro.monthly, com.impulsemirror.app.pro.yearly",
    }).PRODUCT_IDS).toEqual([
      "com.impulsemirror.app.pro.monthly",
      "com.impulsemirror.app.pro.yearly",
    ]);
  });

  it("falls back to the single-value PRODUCT_ID", () => {
    // `base` carries only PRODUCT_ID, which is exactly the deployed state
    // before the yearly product exists.
    expect(loadEnv(sandbox).PRODUCT_IDS)
      .toEqual(["com.impulsemirror.app.pro.monthly"]);
  });

  it("prefers the list when both are set", () => {
    expect(loadEnv({
      ...sandbox,
      PRODUCT_IDS: "com.impulsemirror.app.pro.yearly",
    }).PRODUCT_IDS).toEqual(["com.impulsemirror.app.pro.yearly"]);
  });

  it("refuses to boot with neither, naming both spellings", () => {
    const { PRODUCT_ID: _, ...bare } = sandbox as Record<string, string>;
    expect(() => loadEnv(bare)).toThrow(/PRODUCT_IDS.*PRODUCT_ID/s);
  });
});

/// WP4 — the study consumables ride a SEPARATE list, so a desk that predates
/// them boots unchanged (empty list, study routes refuse) and deleting the
/// subscription later is deleting PRODUCT_IDS, not untangling a shared one.
describe("STUDY_PRODUCT_IDS", () => {
  const sandbox = { ...base, APPLE_ENVIRONMENT: "Sandbox" };

  it("parses the comma-separated list, tolerating whitespace", () => {
    expect(loadEnv({
      ...sandbox,
      STUDY_PRODUCT_IDS:
        "com.impulsemirror.app.study.first, com.impulsemirror.app.study.repeat",
    }).STUDY_PRODUCT_IDS).toEqual([
      "com.impulsemirror.app.study.first",
      "com.impulsemirror.app.study.repeat",
    ]);
  });

  it("defaults to an empty list rather than failing the boot", () => {
    expect(loadEnv(sandbox).STUDY_PRODUCT_IDS).toEqual([]);
  });

  it("trims the study inference key, and leaves it optional", () => {
    expect(loadEnv(sandbox).STUDY_INFERENCE_KEY).toBeUndefined();
    expect(loadEnv({ ...sandbox, STUDY_INFERENCE_KEY: " sk-or-v1-study \n" })
      .STUDY_INFERENCE_KEY).toBe("sk-or-v1-study");
  });
});
