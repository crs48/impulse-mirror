import { readdir, readFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  Environment,
  SignedDataVerifier,
  type JWSTransactionDecodedPayload,
  type ResponseBodyV2DecodedPayload,
} from "@apple/app-store-server-library";

/// Offline StoreKit 2 verification on real Node (0044) — the piece that made
/// Railway worth choosing over an edge runtime (0043's x509 spike). Verifies a
/// device-obtained `jwsRepresentation` against Apple's root CAs with no network
/// call, then hands back the decoded transaction.

const CERTS_DIR = join(dirname(fileURLToPath(import.meta.url)), "..", "certs");

/// Load every committed Apple root CA (.cer, DER). Kept in the repo so
/// verification needs no network; a CI test guards their expiry margin.
export async function loadAppleRootCAs(): Promise<Buffer[]> {
  const files = (await readdir(CERTS_DIR)).filter((f) => f.endsWith(".cer"));
  if (files.length === 0) throw new Error(`no Apple root CAs in ${CERTS_DIR}`);
  return Promise.all(files.map((f) => readFile(join(CERTS_DIR, f))));
}

export interface AppleVerifier {
  verify(jws: string): Promise<JWSTransactionDecodedPayload | null>;
  /// Verify an App Store Server Notification V2 payload (0061).
  ///
  /// The same `SignedDataVerifier`, deliberately: a notification that clears a
  /// paying subscriber's key is at least as security-sensitive as the request
  /// that mints one, and a second, looser verification path would be the weak
  /// half of the pair.
  verifyNotification(jws: string): Promise<ResponseBodyV2DecodedPayload | null>;
}

export async function makeAppleVerifier(opts: {
  environment: "Sandbox" | "Production" | "LocalTesting";
  bundleId: string;
  /// The app's numeric App Store id. **Required by the library when the
  /// environment is Production** — `new SignedDataVerifier(...)` throws
  /// "appAppleId is required when the environment is Production" without it.
  ///
  /// Found by 0061's boundary tests, and it had been latent since 0044: this
  /// module is constructed at import time in `index.ts`, so a desk configured
  /// `APPLE_ENVIRONMENT=Production` would not have failed a request — it would
  /// have failed to **boot**, on the deploy that first took real money. Sandbox
  /// and LocalTesting do not need it, which is exactly why nothing noticed.
  appAppleId?: number;
  appleRootCAs?: Buffer[];
}): Promise<AppleVerifier> {
  const roots = opts.appleRootCAs ?? (await loadAppleRootCAs());
  // 0061 — `LOCAL_TESTING` makes the library skip signature verification, which
  // is the only way a StoreKit Test purchase can be verified at all: Xcode's
  // local store signs with a per-machine certificate that is not in any chain
  // rooted at `certs/`. Everything else about the decode is unchanged, so
  // `issueKey`'s product-id and expiry checks still run — see `env.ts` for the
  // gating this bypass is held to.
  const environment =
    opts.environment === "LocalTesting" ? Environment.LOCAL_TESTING
    : opts.environment === "Sandbox" ? Environment.SANDBOX
    : Environment.PRODUCTION;
  // enableOnlineChecks = false: issuance frequency (≈once per renewal) does not
  // warrant an Apple round trip; the signed chain + expiry is enough (0043).
  const verifier = new SignedDataVerifier(
    roots,
    false,
    environment,
    opts.bundleId,
    opts.appAppleId,
  );

  return {
    async verify(jws) {
      try {
        return await verifier.verifyAndDecodeTransaction(jws);
      } catch {
        return null;
      }
    },
    async verifyNotification(jws) {
      try {
        return await verifier.verifyAndDecodeNotification(jws);
      } catch {
        return null;
      }
    },
  };
}
