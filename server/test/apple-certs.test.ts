import { X509Certificate } from "node:crypto";
import { describe, expect, it } from "vitest";
import { makeAppleVerifier } from "../src/apple.js";
import { loadAppleRootCAs } from "../src/apple.js";

/// Guards the committed Apple root CAs (0044): they verify StoreKit JWS offline,
/// so silent expiry would break issuance in production. Turn that future
/// failure into a loud CI failure with a 6-month margin.
describe("Apple root CAs", () => {
  it("are present and parse as certificates", async () => {
    const roots = await loadAppleRootCAs();
    expect(roots.length).toBeGreaterThanOrEqual(3);
    for (const der of roots) {
      expect(() => new X509Certificate(der)).not.toThrow();
    }
  });

  it("do not expire within the next 6 months", async () => {
    const sixMonths = new Date(Date.now() + 182 * 86_400_000);
    for (const der of await loadAppleRootCAs()) {
      const cert = new X509Certificate(der);
      expect(
        new Date(cert.validTo) > sixMonths,
        `Apple root CA "${cert.subject}" expires ${cert.validTo}; download the current roots into server/certs`,
      ).toBe(true);
    }
  });
});

/// 0061 — what `APPLE_ENVIRONMENT=LocalTesting` actually opens, measured rather
/// than assumed.
///
/// The mode exists so a locally-minted proof can reach the real `issueKey`
/// instead of a stub standing where the gate should be. That is a signature
/// bypass, and the question worth answering in a test is how far it reaches.
///
/// It reaches exactly one environment. Apple's library checks the decoded
/// payload's `environment` against the configured one *after* skipping the
/// signature, so a harness proof is not a skeleton key: a Sandbox or Production
/// desk refuses it, and a LocalTesting desk refuses a real Sandbox transaction.
/// `scripts/verify-paid-loop.sh` mints exactly the payload asserted here.
describe("LocalTesting verification", () => {
  const BUNDLE_ID = "app.attentionmirror.app";
  const seg = (o: unknown) =>
    Buffer.from(JSON.stringify(o)).toString("base64url");

  function proof(environment: string) {
    const payload = {
      originalTransactionId: "2000000999000111",
      transactionId: "2000000999000111",
      productId: "app.attentionmirror.app.pro.monthly",
      bundleId: BUNDLE_ID,
      type: "Auto-Renewable Subscription",
      environment,
      purchaseDate: Date.now(),
      expiresDate: Date.now() + 30 * 86_400_000,
    };
    return `${seg({ alg: "ES256" })}.${seg(payload)}.${Buffer.from("harness").toString("base64url")}`;
  }

  it("decodes an unsigned proof that declares itself LocalTesting", async () => {
    const verifier = await makeAppleVerifier({
      environment: "LocalTesting",
      bundleId: BUNDLE_ID,
    });
    const txn = await verifier.verify(proof("LocalTesting"));
    expect(txn?.originalTransactionId).toBe("2000000999000111");
  });

  it("refuses the same proof claiming any other environment", async () => {
    const verifier = await makeAppleVerifier({
      environment: "LocalTesting",
      bundleId: BUNDLE_ID,
    });
    for (const environment of ["Sandbox", "Production", "Xcode"]) {
      expect(await verifier.verify(proof(environment))).toBeNull();
    }
  });

  it("REFUSES a LocalTesting proof on a Sandbox desk", async () => {
    // The property that bounds the bypass. If this ever passes, a harness proof
    // works against a deployed desk and `LocalTesting` stops being a mode and
    // starts being a hole.
    const verifier = await makeAppleVerifier({
      environment: "Sandbox",
      bundleId: BUNDLE_ID,
    });
    expect(await verifier.verify(proof("LocalTesting"))).toBeNull();
  });

  it("REFUSES a LocalTesting proof on a Production desk", async () => {
    const verifier = await makeAppleVerifier({
      environment: "Production",
      bundleId: BUNDLE_ID,
      // Required by the library in this environment, and the reason
      // `APP_APPLE_ID` exists — without it the constructor throws and a
      // production desk never boots. See src/apple.ts.
      appAppleId: 6478210001,
    });
    expect(await verifier.verify(proof("LocalTesting"))).toBeNull();
  });
});
