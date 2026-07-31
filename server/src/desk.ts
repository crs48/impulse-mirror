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

/// How long a pilot key lives (0056). Ten days against the seven-day re-issue
/// rule below, which leaves a **three-day overlap**: a device can obtain its next
/// key while the current one still works.
///
/// The overlap is the point. Without it, one unreachable Sunday costs a whole
/// week's review — the device would be refused a new key until day seven and
/// hold a dead one from day seven. Widening it widens the leak window by the
/// same amount, which is why it is three days and not three weeks.
export const PILOT_KEY_LIFE_DAYS = 10;

/// How old a key must be before the desk will replace it. Unchanged from 0053 —
/// it is the other half of the overlap arithmetic and moving it moves the
/// overlap.
export const PILOT_REISSUE_AFTER_DAYS = 7;

export type PilotResult =
  /// `workspaceId` is where OpenRouter says the key landed — read back, not
  /// assumed. Undefined when no workspace was configured, null when the
  /// read-back failed. The route logs and alerts on a mismatch.
  | {
      ok: true;
      key: string;
      /// The primary model, kept for clients that predate 0056.
      model: string;
      /// The primary model followed by its fallbacks, in preference order. The
      /// writer walks this before declaring a week lost, so a retired model id
      /// costs at most one renewal cycle rather than an app release.
      models: string[];
      /// When the provider will stop honouring this key. The client renews
      /// three days before it.
      expiresAt: Date;
      /// True when this replaced an existing key rather than being a first
      /// issue — the renewal/first-issue split the daily summary reports.
      renewal: boolean;
      workspaceId?: string | null;
    }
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
  //
  // Since 0056 this column is also the desk's only per-week signal: with weekly
  // rotation, an `issued_at` inside the last eight days means that install woke
  // up and tried to write a review. It is the closest thing to "are the reviews
  // still being created" that costs no new endpoint and no new identifier.
  if (prior && now.getTime() - prior.issuedAt.getTime()
      < PILOT_REISSUE_AFTER_DAYS * 86_400_000) {
    return { ok: false, reason: "already_issued_this_week" };
  }

  // 0056 — deliberately NOT deleting the prior key. The provider expires it on
  // its own three days from now, and deleting it here would destroy the overlap:
  // a device that renews successfully but fails to persist the new key (a
  // locked-device Keychain write, the failure `pilotId()` already documents) is
  // then left with no working key and a desk that refuses to mint for a week.
  const renewal = prior != null;
  const expiresAt = new Date(now.getTime() + PILOT_KEY_LIFE_DAYS * 86_400_000);

  const minted = await deps.openrouter.createKey({
    name: id,
    limitUsd: deps.env.WEEKLY_LIMIT_USD,
    expiresAt,
  });

  await deps.ledger.upsert({
    originalTransactionId: id,
    keyHash: minted.hash,
    productId: "pilot",
    // The key's own expiry, so `pruneLapsed` reconciles a week after the
    // provider already stopped honouring it — belt and braces, not the
    // mechanism.
    expiresAt,
  });
  await deps.ledger.audit(renewal ? "rotated" : "issued", id);

  return {
    ok: true,
    key: minted.key,
    model: deps.env.REVIEW_MODEL,
    models: [deps.env.REVIEW_MODEL, ...deps.env.REVIEW_MODEL_FALLBACKS],
    expiresAt,
    renewal,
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
