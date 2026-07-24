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
});
