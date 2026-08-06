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
  BUNDLE_ID: "app.attentionmirror.app",
  PRODUCT_ID: "app.attentionmirror.app.pro.monthly",
  REVIEW_MODEL: "z-ai/glm-5.2",
  INTERNAL_TOKEN: "internal",
};

describe("APPLE_ENVIRONMENT", () => {
  it("accepts the two deployed values", () => {
    for (const APPLE_ENVIRONMENT of ["Sandbox", "Production"] as const) {
      expect(loadEnv({ ...base, APPLE_ENVIRONMENT }).APPLE_ENVIRONMENT)
        .toBe(APPLE_ENVIRONMENT);
    }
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
