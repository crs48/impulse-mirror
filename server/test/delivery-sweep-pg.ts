/// The delivery sweep against a REAL Postgres (0063).
///
/// `desk.test.ts` proves the bucketing with a fake ledger, and a fake ledger
/// necessarily reimplements the SQL it is standing in for — so the correlated
/// subquery in `makeLedger.deliveryRoll`, the `received_on >= …` date
/// comparison and the `expires_at > now()` filter are exactly the parts those
/// tests cannot reach. This runs the real query against the harness's throwaway
/// cluster, which is the only place both halves exist at once.
///
/// Run by `scripts/verify-weekly-review.sh` with `DATABASE_URL` already
/// exported. Exits non-zero with a readable message on the first failure.

import { inArray } from "drizzle-orm";
import { makeDb, makeLedger, entitlements, reviewReceipts } from "../src/db.js";
import { sweepDeliveries, DELIVERY_WINDOW_DAYS, type Deps } from "../src/desk.js";

const db = makeDb(process.env.DATABASE_URL!);
const ledger = makeLedger(db);

const NOW = new Date();
const days = (n: number) => new Date(NOW.getTime() - n * 86_400_000);
const day = (d: Date) => d.toISOString().slice(0, 10);

function check(label: string, actual: unknown, expected: unknown) {
  const ok = JSON.stringify(actual) === JSON.stringify(expected);
  console.log(`  ${ok ? "✓" : "✗"} ${label}${ok ? "" : ` — got ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`}`);
  if (!ok) process.exitCode = 1;
  return ok;
}

/// The rows this file owns, so it can run against a database the rest of the
/// harness is also using without disturbing its assertions.
const IDS = ["sweep:settled", "sweep:quiet", "sweep:dormant", "sweep:stale",
             "sweep:lapsed"];

async function seed() {
  // Scoped to this file's own ids: the harness asserts on the receipt the real
  // app sent, and a blanket delete here would quietly undo that.
  await db.delete(reviewReceipts)
    .where(inArray(reviewReceipts.originalTransactionId, IDS));
  await db.delete(entitlements)
    .where(inArray(entitlements.originalTransactionId, IDS));

  const live = new Date(NOW.getTime() + 30 * 86_400_000);
  const rows = [
    // Renewed yesterday and reported: settled.
    { originalTransactionId: "sweep:settled", keyHash: "h", productId: "pilot",
      expiresAt: live, issuedAt: days(1) },
    // Renewed yesterday, never reported: OUR bug.
    { originalTransactionId: "sweep:quiet", keyHash: "h", productId: "pilot",
      expiresAt: live, issuedAt: days(1) },
    // Has not renewed in a month: the device never woke.
    { originalTransactionId: "sweep:dormant", keyHash: "h", productId: "pilot",
      expiresAt: live, issuedAt: days(30) },
    // Renewed recently, but its only receipt is older than the grace line —
    // the case a naive "has it EVER reported" query would call healthy forever.
    { originalTransactionId: "sweep:stale", keyHash: "h", productId: "pilot",
      expiresAt: live, issuedAt: days(1) },
    // Lapsed: owed nothing, so its silence is not a delinquency.
    { originalTransactionId: "sweep:lapsed", keyHash: null, productId: "pilot",
      expiresAt: days(10), issuedAt: days(30) },
  ];
  for (const r of rows) {
    await db.insert(entitlements).values(r).onConflictDoUpdate({
      target: entitlements.originalTransactionId,
      set: { expiresAt: r.expiresAt, issuedAt: r.issuedAt },
    });
  }

  await db.insert(reviewReceipts).values([
    { originalTransactionId: "sweep:settled", week: day(days(2)),
      outcome: "produced", errorCode: null, receivedOn: day(days(2)) },
    { originalTransactionId: "sweep:stale", week: day(days(40)),
      outcome: "produced", errorCode: null,
      receivedOn: day(days(DELIVERY_WINDOW_DAYS + 3)) },
  ]);
}

async function main() {
  console.log("▸ the delivery sweep, against real SQL");
  await seed();

  const deps = { ledger, env: {}, apple: {}, openrouter: {} } as unknown as Deps;

  // Assert the roll itself before bucketing it. The first version of this file
  // read verdicts out of `delinquent` alone and defaulted anything missing to
  // "settled" — which is how a query returning the wrong receipt for every row
  // looked like four passing checks.
  const roll = await ledger.deliveryRoll(NOW, DELIVERY_WINDOW_DAYS, 8);
  const rolled = (id: string) => roll.find((r) => r.originalTransactionId === id);
  check("the roll covers every live subscription",
        IDS.filter((id) => rolled(id) != null).sort(),
        ["sweep:dormant", "sweep:quiet", "sweep:settled", "sweep:stale"]);
  check("and correlates each receipt to its OWN subscription",
        [rolled("sweep:settled")?.outcome, rolled("sweep:quiet")?.outcome],
        ["produced", null]);

  const sweep = await sweepDeliveries(deps);
  const verdict = (id: string) =>
    sweep.delinquent.find((d) => d.id === id)?.bucket
      ?? (rolled(id) == null ? "absent" : "settled");

  check("a reported week is settled", verdict("sweep:settled"), "settled");
  check("renewed and silent is started_not_finished (ours)",
        verdict("sweep:quiet"), "started_not_finished");
  check("never renewed and silent is missing_start",
        verdict("sweep:dormant"), "missing_start");
  // The grace line, tested from the far side. A receipt from before the window
  // must not keep an install looking healthy — this is the assertion the fake
  // ledger's date arithmetic could always have got wrong in the same direction
  // as the code it was standing in for.
  check("a receipt older than the grace line does not count as settled",
        verdict("sweep:stale"), "started_not_finished");
  check("a lapsed subscription is not swept at all",
        sweep.delinquent.some((d) => d.id === "sweep:lapsed"), false);

  // ...and the same row, once its receipt is inside the window.
  await db.insert(reviewReceipts).values({
    originalTransactionId: "sweep:stale", week: day(days(2)),
    outcome: "failed", errorCode: "upstream_429", receivedOn: day(days(2)),
  });
  const after = await sweepDeliveries(deps);
  check("...and settles once a receipt lands inside it",
        after.delinquent.some((d) => d.id === "sweep:stale"), false);
  check("a failed week is settled AND counted as failed",
        after.settledFailed >= 1, true);

  // Retention. The stale receipt is ~two weeks old, well inside the real
  // 13-week window, so a one-week window is what actually proves the delete
  // bites rather than silently matching nothing.
  const pruned = await ledger.pruneReceipts(NOW, 1);
  check("retention deletes receipts past the window", pruned >= 1, true);

  process.exit(process.exitCode ?? 0);
}

main().catch((e) => {
  console.error(`  ✗ the sweep threw: ${e}`);
  process.exit(1);
});
