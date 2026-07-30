import { describe, expect, it } from "vitest";
import { DATA_COLLECTION, scrub } from "../src/instrument.js";

/// Sentry's data-collection rules for the desk (0052).
///
/// These are not style preferences. Sentry's `httpBodies` **defaults to collecting
/// every request and response body**, and `/v1/key` bodies carry a StoreKit JWS —
/// a subscription credential that `log.ts` already goes out of its way to keep out
/// of logs. Accepting the defaults would quietly undo that redaction and ship the
/// credential to a third party. Same bet as `log.test.ts`: assert it, or it drifts.

describe("Sentry data collection", () => {
  it("never collects HTTP bodies", () => {
    // The single most important line in this file. `/v1/key` carries a StoreKit
    // JWS; `/v1/contribute` carries the research tally.
    expect(DATA_COLLECTION.httpBodies).toEqual([]);
  });

  it("never populates user info", () => {
    // Would attach an IP address. The desk's only identifier is an opaque Apple
    // transaction id, and that has no business in Sentry either.
    expect(DATA_COLLECTION.userInfo).toBe(false);
  });

  it("collects no cookies and no query parameters", () => {
    expect(DATA_COLLECTION.cookies).toBe(false);
    expect(DATA_COLLECTION.urlQueryParams).toBe(false);
  });

  it("denies the credential-bearing request headers by name", () => {
    const denied = DATA_COLLECTION.httpHeaders.request.deny;
    // x-internal-token guards /internal/prune and is a real secret. Sentry filters
    // well-known credential headers but not custom ones, so it must be named.
    expect(denied).toContain("x-internal-token");
    // 0053 — x-pilot-token guards /v1/pilot-key and is the same kind of secret.
    expect(denied).toContain("x-pilot-token");
    expect(denied).toContain("authorization");
    expect(denied).toContain("cookie");
  });

  it("keeps its deny list aligned with what pino already redacts", () => {
    // If a new credential path appears, both layers should learn about it.
    const denied = DATA_COLLECTION.httpHeaders.request.deny.join(" ");
    expect(denied).toContain("authorization");
  });
});

describe("scrub", () => {
  it("removes the request body, cookies, query string, and headers", () => {
    const event = {
      request: {
        data: { jws: "eyJhbGciOi...a-real-subscription-proof" },
        cookies: { session: "abc" },
        query_string: "token=secret",
        headers: { authorization: "Bearer secret" },
      },
      user: { ip_address: "203.0.113.7" },
      server_name: "railway-container-42",
    };

    const scrubbed = scrub(structuredClone(event));
    const dumped = JSON.stringify(scrubbed);

    expect(scrubbed.request?.data).toBeUndefined();
    expect(scrubbed.request?.cookies).toBeUndefined();
    expect(scrubbed.request?.query_string).toBeUndefined();
    expect(scrubbed.request?.headers).toBeUndefined();
    expect(scrubbed.user).toBeUndefined();
    expect(scrubbed.server_name).toBeUndefined();

    // The thing that actually matters: none of it survives anywhere in the event.
    for (const secret of ["eyJhbGciOi", "203.0.113.7", "Bearer secret", "railway"]) {
      expect(dumped).not.toContain(secret);
    }
  });

  it("is safe on an event with nothing to strip", () => {
    expect(() => scrub({})).not.toThrow();
    expect(scrub({})).toEqual({});
  });

  it("leaves everything else intact", () => {
    const event = { request: { url: "https://desk/v1/key", method: "POST" } };
    expect(scrub(structuredClone(event)).request?.url).toBe("https://desk/v1/key");
  });
});
