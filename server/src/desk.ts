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
  | {
      ok: true;
      key: string;
      /// The primary model, kept for clients that predate 0056's grant shape.
      model: string;
      /// The primary model followed by its fallbacks, in preference order.
      models: string[];
      /// When the provider stops honouring this key. The client renews three
      /// days before it.
      expiresAt: Date;
      /// True when this replaced an existing key rather than being a first issue.
      renewal: boolean;
      workspaceId?: string | null;
    }
  | { ok: false; reason: "not_entitled" | "already_issued_this_week" };

/// Verify a StoreKit 2 JWS and hand back a freshly minted, capped key.
///
/// ## 0061 — the pilot's policy, back-ported
///
/// This function was written in 0044 and never called: the app had no StoreKit,
/// so `/v1/key` has issued nothing, ever. Meanwhile 0056 taught the *pilot* path
/// four things at some cost, and none of them reached here. All four are now the
/// same on both routes, and the differences that remain are the ones that should
/// differ — the proof, and the ledger key.
///
/// | Property | Why |
/// | --- | --- |
/// | Ten-day key life | The key dies on schedule even if this desk, its database and its prune cron are all down. Without it a minted key is immortal, and the only bound left is the account balance |
/// | Seven-day re-issue rule | The client's renewal window is three days wide, so without this every wake inside it mints |
/// | Prior key is **kept** | The three-day overlap. A device that renews and then fails to persist — a locked-device Keychain write — must not be left with nothing |
/// | `models` + `expiresAt` in the grant | A retired model costs one renewal cycle instead of an App Store release, and the client can only renew on time if it knows when the key dies |
///
/// Still deliberately a separate function from `issuePilotKey` (0053's reasoning
/// stands): retiring the pilot must be a deletion, not surgery on the gate that
/// protects revenue.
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

  // 0061 — the pilot's weekly rule. `issuedAt` moves on every mint, so this is
  // "was a key issued to this subscription within the last 7 days". Not audited
  // as `refused`: this is the rule working, and a row per polite retry would
  // bury the events that matter.
  if (prior && now.getTime() - prior.issuedAt.getTime()
      < REISSUE_AFTER_DAYS * 86_400_000) {
    return { ok: false, reason: "already_issued_this_week" };
  }

  // 0061 — deliberately NOT deleting the prior key. It ages out inside the
  // overlap instead. Deleting it here would strand a device that renews
  // successfully but fails to persist the new key, with no working key and a
  // desk that now refuses to mint for a week.
  const renewal = prior != null;
  const keyExpiresAt = new Date(now.getTime() + KEY_LIFE_DAYS * 86_400_000);

  const minted = await deps.openrouter.createKey({
    name: `am-${originalTransactionId}`,
    limitUsd: deps.env.WEEKLY_LIMIT_USD,
    expiresAt: keyExpiresAt,
  });

  await deps.ledger.upsert({
    originalTransactionId,
    keyHash: minted.hash,
    productId: txn.productId!,
    // The SUBSCRIPTION's expiry, not the key's. This column is what
    // `pruneLapsed` reconciles against, so it must carry Apple's answer to "is
    // this person still paying" rather than ours to "when does this credential
    // die". Conflating the two is the easiest mistake available here.
    expiresAt: new Date(txn.expiresDate!),
  });
  await deps.ledger.audit(renewal ? "rotated" : "issued", originalTransactionId);

  return {
    ok: true,
    key: minted.key,
    model: deps.env.REVIEW_MODEL,
    models: [deps.env.REVIEW_MODEL, ...deps.env.REVIEW_MODEL_FALLBACKS],
    expiresAt: keyExpiresAt,
    renewal,
    workspaceId: minted.workspaceId,
  };
}

/// The pilot id prefix. Every pilot row in `entitlements` carries it, so a
/// pilot grant is distinguishable from a real subscription by primary key alone
/// — which is what makes "delete the pilot" a `where original_transaction_id
/// like 'pilot:%'` and not an archaeology exercise.
export const PILOT_PREFIX = "pilot:";

/// How long a minted key lives (0056). Ten days against the seven-day re-issue
/// rule below, which leaves a **three-day overlap**: a device can obtain its next
/// key while the current one still works.
///
/// The overlap is the point. Without it, one unreachable Sunday costs a whole
/// week's review — the device would be refused a new key until day seven and
/// hold a dead one from day seven. Widening it widens the leak window by the
/// same amount, which is why it is three days and not three weeks.
///
/// **Renamed from `PILOT_KEY_LIFE_DAYS` by 0061**, which back-ported the policy
/// to `issueKey`. The prefix had become a lie: this is now the life of every key
/// the desk mints, pilot or paid, and a `PILOT_` constant in the paid path would
/// have read as a leftover rather than a shared rule.
export const KEY_LIFE_DAYS = 10;

/// How old a key must be before the desk will replace it. Unchanged from 0053 —
/// it is the other half of the overlap arithmetic and moving it moves the
/// overlap. Shared by both routes since 0061; see the note above on the rename.
export const REISSUE_AFTER_DAYS = 7;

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
      < REISSUE_AFTER_DAYS * 86_400_000) {
    return { ok: false, reason: "already_issued_this_week" };
  }

  // 0056 — deliberately NOT deleting the prior key. The provider expires it on
  // its own three days from now, and deleting it here would destroy the overlap:
  // a device that renews successfully but fails to persist the new key (a
  // locked-device Keychain write, the failure `pilotId()` already documents) is
  // then left with no working key and a desk that refuses to mint for a week.
  const renewal = prior != null;
  const expiresAt = new Date(now.getTime() + KEY_LIFE_DAYS * 86_400_000);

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

/// The notification types that mean "this subscription is over, now" (0061).
///
/// Everything else Apple sends is a renewal, a price-consent prompt, or a
/// status change we learn about anyway the next time the device presents a
/// proof — and a device presents one every week. Acting only on the terminal
/// events keeps this handler small enough to reason about, and keeps a
/// mis-classified event from revoking a paying subscriber's key.
///
/// `REFUND` and `REVOKE` matter as much as `EXPIRED`: a refunded subscriber
/// keeps a valid-looking transaction, and only Apple can tell us it was undone.
export const TERMINAL_NOTIFICATIONS = new Set([
  "EXPIRED",
  "REFUND",
  "REVOKE",
  "GRACE_PERIOD_EXPIRED",
]);

export type NotificationOutcome = "cleared" | "ignored" | "unknown_subscription";

/// Act on one verified App Store Server Notification.
///
/// Split from the route for the same reason `issueKey` is: the interesting
/// behaviour is a decision table, and a decision table deserves a test that does
/// not need HTTP.
///
/// ## Why this closes a seventeen-day window
///
/// Without it, a cancellation reaches us only through `pruneLapsed`, which runs
/// daily against a seven-day grace — and the key it would delete lives ten days
/// regardless. So a cancelled subscriber could generate reviews for up to
/// **~17 days**. Not a leak so much as an unadvertised grace period, but it
/// should be a decision rather than the emergent product of two constants.
export async function applyNotification(
  deps: Deps,
  notificationType: string,
  originalTransactionId: string | undefined,
): Promise<NotificationOutcome> {
  if (!TERMINAL_NOTIFICATIONS.has(notificationType)) return "ignored";
  // TEST notifications carry no transaction, which is what makes them safe to
  // send at a production URL — there is nothing for this to act on.
  if (!originalTransactionId) return "ignored";

  const row = await deps.ledger.find(originalTransactionId);
  if (!row) return "unknown_subscription";

  if (row.keyHash) await deps.openrouter.deleteKey(row.keyHash);
  await deps.ledger.clearKey(originalTransactionId);
  await deps.ledger.audit("pruned", originalTransactionId);
  return "cleared";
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
