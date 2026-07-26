import { describe, expect, it } from "vitest";
import {
  APP_CODES, DELIBERATIONS, REASON_CODES, WITHHELD_APP_CODES, payloadSchema,
} from "../src/corpus.js";
import { makeRateLimiter } from "../src/ratelimit.js";

/// The corpus's wire contract and the rate limiter (0052). The database-level
/// guarantees (CHECK constraints, the k-anonymity views, the role separation) are
/// exercised by `scripts/verify-corpus.sh` against a real Postgres — SQL semantics
/// are not something a mock can attest to.

const validPayload = {
  schema: 1 as const,
  week: "2026-W30",
  appVersion: "0.1.0",
  platform: "iOS" as const,
  cells: [
    {
      app: "instagram" as const,
      reason: "lonely" as const,
      hour: 23,
      reaches: 8,
      opens: 6,
      deliberation: "quick" as const,
    },
  ],
};

describe("payload schema", () => {
  it("accepts a well-formed tally", () => {
    expect(payloadSchema.safeParse(validPayload).success).toBe(true);
  });

  it("rejects free text in a reason — the whole point of the closed vocabulary", () => {
    const bad = {
      ...validPayload,
      cells: [{ ...validPayload.cells[0], reason: "i felt terrible today" }],
    };
    expect(payloadSchema.safeParse(bad).success).toBe(false);
  });

  it("rejects an app name that is not a shipped code", () => {
    const bad = {
      ...validPayload,
      cells: [{ ...validPayload.cells[0], app: "My Therapist's Portal" }],
    };
    expect(payloadSchema.safeParse(bad).success).toBe(false);
  });

  it("rejects any unknown key, rather than silently dropping it", () => {
    // If a future client starts sending a field we never agreed to — a device id,
    // say — we want a 400, not a quiet write that discards it.
    const withId = { ...validPayload, deviceId: "abc-123" };
    expect(payloadSchema.safeParse(withId).success).toBe(false);

    const cellWithExtra = {
      ...validPayload,
      cells: [{ ...validPayload.cells[0], reasonLabel: "because I was sad" }],
    };
    expect(payloadSchema.safeParse(cellWithExtra).success).toBe(false);
  });

  it("rejects a date where a week belongs", () => {
    for (const week of ["2026-07-24", "2026W30", "26-W30", ""]) {
      expect(payloadSchema.safeParse({ ...validPayload, week }).success).toBe(false);
    }
  });

  it("rejects an out-of-range hour and impossible counts", () => {
    const cell = validPayload.cells[0];
    for (const hour of [-1, 24, 1.5]) {
      expect(
        payloadSchema.safeParse({ ...validPayload, cells: [{ ...cell, hour }] }).success,
      ).toBe(false);
    }
    // More opens than reaches is not a thing that can happen.
    expect(
      payloadSchema.safeParse({
        ...validPayload,
        cells: [{ ...cell, reaches: 2, opens: 3 }],
      }).success,
    ).toBe(false);
    // A zero-reach cell carries no information and should not have been sent.
    expect(
      payloadSchema.safeParse({
        ...validPayload,
        cells: [{ ...cell, reaches: 0, opens: 0 }],
      }).success,
    ).toBe(false);
  });

  it("rejects an unknown schema version rather than coercing it", () => {
    expect(payloadSchema.safeParse({ ...validPayload, schema: 2 }).success).toBe(false);
  });

  it("bounds the cell count so one request cannot bulk-load the corpus", () => {
    const many = Array.from({ length: 2_001 }, () => validPayload.cells[0]);
    expect(payloadSchema.safeParse({ ...validPayload, cells: many }).success).toBe(false);
    expect(payloadSchema.safeParse({ ...validPayload, cells: [] }).success).toBe(false);
  });

  it("keeps its vocabularies aligned with the client's", () => {
    // The Swift side is the source of truth; these counts are the tripwire for
    // the two drifting apart. 13 CanonicalReason keys + `none`.
    expect(REASON_CODES).toHaveLength(14);
    // 33 SchemeRegistry apps + `other`.
    expect(APP_CODES).toHaveLength(34);
    // 3 timing buckets + `unknown` (0045: the client no longer records timing).
    expect(DELIBERATIONS).toHaveLength(4);
    expect(DELIBERATIONS).toContain("unknown");
    // Every withheld code is a real app code.
    for (const code of WITHHELD_APP_CODES) {
      expect(APP_CODES).toContain(code);
    }
  });
});

describe("rate limiter", () => {
  it("allows honest use and rejects a flood from one caller", () => {
    let t = 0;
    const limiter = makeRateLimiter({ limit: 20, windowMs: 3_600_000, now: () => t });
    for (let i = 0; i < 20; i++) expect(limiter.allow("203.0.113.7")).toBe(true);
    expect(limiter.allow("203.0.113.7")).toBe(false);
  });

  it("does not let one caller's flood block another", () => {
    let t = 0;
    const limiter = makeRateLimiter({ limit: 2, windowMs: 3_600_000, now: () => t });
    limiter.allow("198.51.100.1");
    limiter.allow("198.51.100.1");
    expect(limiter.allow("198.51.100.1")).toBe(false);
    expect(limiter.allow("198.51.100.2")).toBe(true);
  });

  it("rolls the window lazily, with no timer", () => {
    let t = 0;
    const limiter = makeRateLimiter({ limit: 1, windowMs: 1_000, now: () => t });
    expect(limiter.allow("203.0.113.7")).toBe(true);
    expect(limiter.allow("203.0.113.7")).toBe(false);
    t = 1_001;
    expect(limiter.allow("203.0.113.7")).toBe(true);
  });

  it("counts an unknown address rather than waving it through", () => {
    let t = 0;
    const limiter = makeRateLimiter({ limit: 1, windowMs: 1_000, now: () => t });
    expect(limiter.allow(undefined)).toBe(true);
    expect(limiter.allow(undefined)).toBe(false);
  });

  it("does not retain the address it was given", () => {
    // The bucket key must be a salted hash, so the raw address is not recoverable
    // from anything the limiter holds.
    let t = 0;
    const limiter = makeRateLimiter({ limit: 5, windowMs: 1_000, now: () => t });
    limiter.allow("203.0.113.7");
    expect(JSON.stringify(limiter)).not.toContain("203.0.113.7");
    expect(limiter.size).toBe(1);
  });
});
