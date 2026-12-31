import { describe, expect, it } from "vitest";
import {
  APP_CODES, CATEGORY_CODES, WITHHELD_APP_CODES, payloadSchema,
} from "../src/corpus.js";
import { makeRateLimiter } from "../src/ratelimit.js";

/// The corpus's wire contract and the rate limiter (0052). The database-level
/// guarantees (CHECK constraints, the k-anonymity views, the role separation) are
/// exercised by `scripts/verify-corpus.sh` against a real Postgres — SQL semantics
/// are not something a mock can attest to.

const validPayload = {
  schema: 4 as const,
  week: "2026-W30",
  appVersion: "0.1.0",
  platform: "iOS" as const,
  cells: [
    {
      app: "instagram" as const,
      category: "social" as const,
      hour: 23,
      reaches: 8,
    },
  ],
};

/// A cell from a category that buckets on the device: category, no app. This
/// is the shape every dating and news reach arrives in (0061).
const bucketedCell = { category: "dating" as const, hour: 23, reaches: 4 };

describe("payload schema", () => {
  it("accepts a well-formed tally", () => {
    expect(payloadSchema.safeParse(validPayload).success).toBe(true);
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
    // A zero-reach cell carries no information and should not have been sent.
    expect(
      payloadSchema.safeParse({
        ...validPayload,
        cells: [{ ...cell, reaches: 0 }],
      }).success,
    ).toBe(false);
  });

  it("rejects an unknown schema version rather than coercing it", () => {
    // 1 is the pre-0054 shape; 2 is the 33-app vocabulary; 3 is the per-app
    // shape before categories. All gone, and a future 5 is not something this
    // build can be trusted to understand.
    for (const schema of [1, 2, 3, 5]) {
      expect(payloadSchema.safeParse({ ...validPayload, schema }).success).toBe(false);
    }
  });

  it("bounds the cell count so one request cannot bulk-load the corpus", () => {
    const many = Array.from({ length: 2_001 }, () => validPayload.cells[0]);
    expect(payloadSchema.safeParse({ ...validPayload, cells: many }).success).toBe(false);
    expect(payloadSchema.safeParse({ ...validPayload, cells: [] }).success).toBe(false);
  });

  it("accepts a bucketed cell, which carries no app at all", () => {
    // The whole point of the category dimension: a dating reach arrives as
    // its category. An absent app is the design, not a malformed client.
    expect(payloadSchema.safeParse({ ...validPayload, cells: [bucketedCell] }).success)
      .toBe(true);
  });

  it("still rejects a cell with neither an app nor a category", () => {
    const { category, ...noCategory } = bucketedCell;
    expect(payloadSchema.safeParse({ ...validPayload, cells: [noCategory] }).success)
      .toBe(false);
  });

  it("rejects an unknown category", () => {
    expect(payloadSchema.safeParse({
      ...validPayload,
      cells: [{ ...bucketedCell, category: "astrology" }],
    }).success).toBe(false);
  });

  /// The database enforces the same closed vocabularies as the zod schema, via
  /// CHECK constraints in the migrations. Those are SQL and cannot be executed
  /// here, but they CAN be read: the constraint text is the contract, and a
  /// code in APP_CODES that the newest constraint does not list would be
  /// rejected on insert. That is exactly what happened when the catalog grew
  /// from 33 to 221 and the constraint was left at 33.
  it("has a CHECK constraint covering every app and category code", async () => {
    const fs = await import("node:fs/promises");
    const dir = new URL("../drizzle/", import.meta.url);
    const files = (await fs.readdir(dir)).filter((f) => f.endsWith(".sql")).sort();
    const sql = (
      await Promise.all(files.map((f) => fs.readFile(new URL(f, dir), "utf8")))
    ).join("\n");

    // The last definition of each constraint is the one in force.
    const lastBlock = (name: string) => {
      const parts = sql.split(`ADD CONSTRAINT "${name}" CHECK`);
      return parts.length > 1 ? parts[parts.length - 1] : "";
    };
    const appBlock = lastBlock("cells_app_closed");
    for (const code of APP_CODES) {
      expect(appBlock, `app_code '${code}' is not in the CHECK constraint`)
        .toContain(`'${code}'`);
    }
    const catBlock = lastBlock("cells_category_closed");
    for (const code of CATEGORY_CODES) {
      expect(catBlock, `category_code '${code}' is not in the CHECK constraint`)
        .toContain(`'${code}'`);
    }
  });

  it("keeps its vocabularies aligned with the client's", () => {
    // The Swift side is the source of truth; this count is the tripwire for
    // the two drifting apart. 194 SchemeRegistry apps + `other`
    // (0094 browsers; was 192 at 0088, 145 at 0061, 33 before that).
    expect(APP_CODES).toHaveLength(195);
    // Nothing is withheld at publish time any more (0061): the sensitive
    // categories bucket on the device, so nothing sensitive arrives.
    expect(WITHHELD_APP_CODES).toHaveLength(0);
    // Every category the client can send is one this schema accepts.
    expect(CATEGORY_CODES).toContain("dating");
    expect(CATEGORY_CODES).toContain("news");
    expect(CATEGORY_CODES).toContain("other");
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
