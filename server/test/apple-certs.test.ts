import { X509Certificate } from "node:crypto";
import { describe, expect, it } from "vitest";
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
