import { readdir, readFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  Environment,
  SignedDataVerifier,
  type JWSTransactionDecodedPayload,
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
}

export async function makeAppleVerifier(opts: {
  environment: "Sandbox" | "Production";
  bundleId: string;
  appleRootCAs?: Buffer[];
}): Promise<AppleVerifier> {
  const roots = opts.appleRootCAs ?? (await loadAppleRootCAs());
  const environment =
    opts.environment === "Sandbox" ? Environment.SANDBOX : Environment.PRODUCTION;
  // enableOnlineChecks = false: issuance frequency (≈once per renewal) does not
  // warrant an Apple round trip; the signed chain + expiry is enough (0043).
  const verifier = new SignedDataVerifier(
    roots,
    false,
    environment,
    opts.bundleId,
  );

  return {
    async verify(jws) {
      try {
        return await verifier.verifyAndDecodeTransaction(jws);
      } catch {
        return null;
      }
    },
  };
}
