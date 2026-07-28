import { describe, expect, it } from "vitest";
import { Writable } from "node:stream";
import pino from "pino";
import { loggerOptions } from "../src/log.js";

/// No-PII log assertion (0044): a JWS, a minted key, and an auth header must
/// never survive into the log stream, but the one allowed identifier does.
describe("logger redaction", () => {
  it("removes jws, key, and authorization from log output", async () => {
    let captured = "";
    const sink = new Writable({
      write(chunk, _enc, cb) {
        captured += chunk.toString();
        cb();
      },
    });
    const log = pino(loggerOptions, sink);

    log.info(
      {
        jws: "eyJ-secret-subscription-proof",
        key: "sk-or-live-should-not-appear",
        req: { headers: { authorization: "Bearer sk-or-mgmt" } },
        originalTransactionId: "otx-1",
      },
      "issued",
    );
    await new Promise((r) => setImmediate(r));

    expect(captured).not.toContain("eyJ-secret-subscription-proof");
    expect(captured).not.toContain("sk-or-live-should-not-appear");
    expect(captured).not.toContain("sk-or-mgmt");
    expect(captured).toContain("otx-1");
  });

  /// 0053 — the pilot's shared secret must not survive either, while the pilot
  /// id (the one identifier the route is allowed to record) must.
  it("removes the pilot token but keeps the pilot id", async () => {
    let captured = "";
    const sink = new Writable({
      write(chunk, _enc, cb) {
        captured += chunk.toString();
        cb();
      },
    });
    const log = pino(loggerOptions, sink);

    log.info(
      {
        pilotToken: "pilot-secret-should-not-appear",
        req: { headers: { "x-pilot-token": "header-secret-should-not-appear" } },
        pilot: "3f8b1c2e-0d4a-4f1b-9c7e-2a5d6b8e0f31",
      },
      "pilot key issued",
    );
    await new Promise((r) => setImmediate(r));

    expect(captured).not.toContain("pilot-secret-should-not-appear");
    expect(captured).not.toContain("header-secret-should-not-appear");
    expect(captured).toContain("3f8b1c2e-0d4a-4f1b-9c7e-2a5d6b8e0f31");
  });
});
