import type { AppleVerifier } from "./apple.js";
import type { OpenRouterClient } from "./openrouter.js";
import type { Ledger } from "./db.js";
import type { Env } from "./env.js";

/// The entitlement desk's business logic (0043/0044), independent of HTTP so it
/// is testable with fakes. Sees subscription proofs, never review content.

export interface Deps {
  apple: AppleVerifier;
  openrouter: OpenRouterClient;
  ledger: Ledger;
  env: Env;
  now?: () => Date;
}

export type IssueResult =
  | { ok: true; key: string; model: string }
  | { ok: false; reason: "not_entitled" };

/// Verify a StoreKit 2 JWS and hand back a freshly minted, capped key.
/// One live key per subscription: any prior key is deleted first
/// (rotate-on-reissue), so an extracted-then-rotated key stops working.
export async function issueKey(deps: Deps, jws: string): Promise<IssueResult> {
  const now = (deps.now ?? (() => new Date()))();
  const txn = await deps.apple.verify(jws);

  const entitled =
    txn != null &&
    txn.productId === deps.env.PRODUCT_ID &&
    typeof txn.expiresDate === "number" &&
    txn.expiresDate > now.getTime() &&
    typeof txn.originalTransactionId === "string";

  if (!entitled || txn == null || txn.originalTransactionId == null) {
    // No id to audit against on a garbage token; a decoded-but-lapsed one is
    // worth recording as a refusal.
    if (txn?.originalTransactionId) {
      await deps.ledger.audit("refused", txn.originalTransactionId);
    }
    return { ok: false, reason: "not_entitled" };
  }

  const originalTransactionId = txn.originalTransactionId;
  const prior = await deps.ledger.find(originalTransactionId);
  const rotating = prior?.keyHash != null;
  if (prior?.keyHash) await deps.openrouter.deleteKey(prior.keyHash);

  const minted = await deps.openrouter.createKey({
    name: `am-${originalTransactionId}`,
    limitUsd: deps.env.WEEKLY_LIMIT_USD,
  });

  await deps.ledger.upsert({
    originalTransactionId,
    keyHash: minted.hash,
    productId: txn.productId!,
    expiresAt: new Date(txn.expiresDate!),
  });
  await deps.ledger.audit(rotating ? "rotated" : "issued", originalTransactionId);

  return { ok: true, key: minted.key, model: deps.env.REVIEW_MODEL };
}

/// Delete OpenRouter keys for subscriptions lapsed past the grace window and
/// forget them in the ledger. Returns how many were pruned (for the summary
/// log and alerting).
export async function pruneLapsed(deps: Deps, graceDays = 7): Promise<number> {
  const now = (deps.now ?? (() => new Date()))();
  const rows = await deps.ledger.lapsedWithKey(now, graceDays);
  for (const row of rows) {
    if (row.keyHash) await deps.openrouter.deleteKey(row.keyHash);
    await deps.ledger.clearKey(row.originalTransactionId);
    await deps.ledger.audit("pruned", row.originalTransactionId);
  }
  return rows.length;
}
