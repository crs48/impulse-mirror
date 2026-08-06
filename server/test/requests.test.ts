import { describe, expect, it } from "vitest";
import { PLATFORMS, STATUSES, requestSchema } from "../src/requests.js";
import { makeRateLimiter } from "../src/ratelimit.js";
import { REDACT_PATHS } from "../src/log.js";

/// The app-request wire contract (0065). The database-level guarantees (the
/// length and charset CHECKs) are exercised against a real Postgres by
/// `scripts/verify-corpus.sh`'s sibling checks — SQL semantics are not
/// something a mock can attest to.

const valid = {
  schema: 1 as const,
  name: "Duolingo",
  platform: "iOS" as const,
  appVersion: "0.1.0",
};

describe("request schema", () => {
  it("accepts a well-formed request", () => {
    expect(requestSchema.safeParse(valid).success).toBe(true);
  });

  it("accepts the punctuation real app names contain", () => {
    for (const name of ["Disney+", "Chess.com", "H&M", "Yahoo! Finance", "Words with Friends"]) {
      expect(requestSchema.safeParse({ ...valid, name }).success, name).toBe(true);
    }
  });

  it("rejects a name over 64 characters", () => {
    expect(requestSchema.safeParse({ ...valid, name: "a".repeat(65) }).success).toBe(false);
    expect(requestSchema.safeParse({ ...valid, name: "a".repeat(64) }).success).toBe(true);
  });

  it("rejects an empty or whitespace-only name", () => {
    expect(requestSchema.safeParse({ ...valid, name: "" }).success).toBe(false);
    expect(requestSchema.safeParse({ ...valid, name: "   " }).success).toBe(false);
  });

  it("rejects an unknown key rather than dropping it", () => {
    // `strict()`. If a future client starts sending a field we did not agree
    // to — an email, say — we want a 400, not a quiet write.
    const withEmail = { ...valid, email: "someone@example.com" };
    expect(requestSchema.safeParse(withEmail).success).toBe(false);
  });

  it("rejects an unknown platform and an unknown schema version", () => {
    expect(requestSchema.safeParse({ ...valid, platform: "Android" }).success).toBe(false);
    expect(requestSchema.safeParse({ ...valid, schema: 2 }).success).toBe(false);
  });

  it("trims before measuring", () => {
    const parsed = requestSchema.safeParse({ ...valid, name: "  Duolingo  " });
    expect(parsed.success && parsed.data.name).toBe("Duolingo");
  });
});

describe("vocabularies", () => {
  it("platforms match the client's", () => {
    expect([...PLATFORMS]).toEqual(["iOS", "macOS"]);
  });

  it("statuses are the queue's, and never reach the app", () => {
    expect([...STATUSES]).toEqual(["new", "queued", "shipped", "declined"]);
  });
});

describe("redaction", () => {
  it("covers the requested name", () => {
    // The route never logs the name, and this is the second lock: a future
    // careless `log.info({ ...parsed.data })` must not put it in a log line.
    expect(REDACT_PATHS).toContain("name");
    expect(REDACT_PATHS).toContain("*.name");
  });
});

describe("rate limiter at the request route's setting", () => {
  it("allows five in a window and refuses the sixth", () => {
    let now = 0;
    const limiter = makeRateLimiter({ limit: 5, windowMs: 3_600_000, now: () => now });
    for (let i = 0; i < 5; i++) expect(limiter.allow("1.2.3.4")).toBe(true);
    expect(limiter.allow("1.2.3.4")).toBe(false);

    // A different caller has their own budget.
    expect(limiter.allow("5.6.7.8")).toBe(true);

    // And the window rolls.
    now += 3_600_001;
    expect(limiter.allow("1.2.3.4")).toBe(true);
  });
});
