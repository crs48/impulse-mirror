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

/// The pilot id prefix. Every pilot row in `entitlements` carries it, so a
/// pilot grant is distinguishable from a real subscription by primary key alone
/// — which is what makes "delete the pilot" a `where original_transaction_id
/// like 'pilot:%'` and not an archaeology exercise.
export const PILOT_PREFIX = "pilot:";

export type PilotResult =
  /// `workspaceId` is where OpenRouter says the key landed — read back, not
  /// assumed. Undefined when no workspace was configured, null when the
  /// read-back failed. The route logs and alerts on a mismatch.
  | { ok: true; key: string; model: string; workspaceId?: string | null }
  | { ok: false; reason: "disabled" | "already_issued_this_week" };

/// The payment-free grant (0053). Deliberately a separate function from
/// `issueKey` rather than a flag inside it: the entitlement path keeps its 403
/// and its tests untouched, and retiring the pilot is deleting this function and
/// its route — not surgery on the gate that will one day protect revenue.
///
/// One key per pilot id per week. That bound is honest-user only: a caller who
/// mints a fresh uuid gets a fresh key, and no amount of server logic fixes that
/// without real device attestation (0043's DeviceCheck note). The ceilings that
/// survive an adversary are OpenRouter's per-key weekly `limit_reset` and the
/// account balance with auto-top-up off.
export async function issuePilotKey(
  deps: Deps,
  pilotId: string,
): Promise<PilotResult> {
  if (!deps.env.PILOT_MODE) return { ok: false, reason: "disabled" };
  const now = (deps.now ?? (() => new Date()))();
  const id = `${PILOT_PREFIX}${pilotId}`;

  const prior = await deps.ledger.find(id);
  // `issuedAt` moves on every mint (see `makeLedger.upsert`), so this is "was a
  // key issued to this pilot within the last 7 days", not "has this pilot ever
  // been seen". Not audited as `refused`: this is the rule working as designed,
  // and an audit row per retry would bury the events that matter.
  if (prior && now.getTime() - prior.issuedAt.getTime() < 7 * 86_400_000) {
    return { ok: false, reason: "already_issued_this_week" };
  }
  if (prior?.keyHash) await deps.openrouter.deleteKey(prior.keyHash);

  const minted = await deps.openrouter.createKey({
    name: id,
    limitUsd: deps.env.WEEKLY_LIMIT_USD,
  });

  await deps.ledger.upsert({
    originalTransactionId: id,
    keyHash: minted.hash,
    productId: "pilot",
    // A real expiry, so the existing prune cron reclaims pilot keys on its own
    // schedule without needing to know what a pilot is.
    expiresAt: new Date(now.getTime() + deps.env.PILOT_EXPIRY_DAYS * 86_400_000),
  });
  await deps.ledger.audit(prior ? "rotated" : "issued", id);

  return {
    ok: true,
    key: minted.key,
    model: deps.env.REVIEW_MODEL,
    workspaceId: minted.workspaceId,
  };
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
