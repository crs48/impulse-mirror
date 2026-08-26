import { drizzle, type NodePgDatabase } from "drizzle-orm/node-postgres";
import { and, eq, lt, sql } from "drizzle-orm";
import {
  date, integer, pgTable, primaryKey, serial, text, timestamp,
} from "drizzle-orm/pg-core";
import pg from "pg";

/// The ledger (0044). Dozens of bytes per subscriber; Postgres is chosen for
/// its managed backups and PITR, not its capacity. Nothing personal lives
/// here: `original_transaction_id` is Apple's opaque, stable per-subscription
/// identifier, not a name, email, or device id.

export const entitlements = pgTable("entitlements", {
  originalTransactionId: text("original_transaction_id").primaryKey(),
  keyHash: text("key_hash"),
  productId: text("product_id").notNull(),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  issuedAt: timestamp("issued_at", { withTimezone: true }).notNull().defaultNow(),
  updatedAt: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow(),
});

export const auditEvents = pgTable("audit_events", {
  id: serial("id").primaryKey(),
  kind: text("kind").notNull(), // issued | rotated | pruned | refused
  originalTransactionId: text("original_transaction_id").notNull(),
  at: timestamp("at", { withTimezone: true }).notNull().defaultNow(),
});

/// The delivery ledger (0063) — the *finish* ping.
///
/// `entitlements.issued_at` has been the desk's only per-week signal, and it is
/// a **start** ping: a renewal means an install woke up and *tried*. What
/// happened next was visible nowhere — success told nobody, and a failure
/// reached Sentry with no identifier attached, so "how many weeks were
/// abandoned" was answerable and "whose" was not.
///
/// One row per subscription per close. Deliberately as coarse as the corpus:
/// `received_on` is a DATE, because the question this table answers is "which
/// week settled how", never "when was this person awake". The vocabularies are
/// closed and CHECK-constrained in the database as well as in zod — the same
/// bet corpus.ts makes, for the same reason.
///
/// What is NOT here: no wake source, no latency, no model id, no timestamp
/// finer than a day. Each has an argument and each would turn an availability
/// signal into a usage trace; the schema is the place that refuses them.
export const reviewReceipts = pgTable(
  "review_receipts",
  {
    originalTransactionId: text("original_transaction_id").notNull(),
    /// The device's own close key, verbatim ("2026-08-09", or "2026-08-09-08"
    /// under a multi-close cadence). Never recomputed here: the close is local
    /// to the device's timezone and DST, and a desk-side week would drift from
    /// it twice a year.
    week: text("week").notNull(),
    outcome: text("outcome").notNull(), // produced | silent | failed
    /// `ReviewError.telemetryCode` — closed by construction on the device, and
    /// pattern-checked here so a forged request cannot widen it into free text.
    errorCode: text("error_code"),
    receivedOn: date("received_on").notNull().defaultNow(),
  },
  (t) => [primaryKey({ columns: [t.originalTransactionId, t.week] })],
);

/// The study ledger (0079/0082, WP4) — one row per PURCHASE of a week study.
///
/// `transaction_id` is the primary key, and that uniqueness is the whole
/// anti-replay design: Apple mints one per consumable purchase, so the same
/// JWS presented twice finds the same row and gets the same credit back —
/// which is also the lost-local-record recovery path (a reinstalling device
/// re-presents its unfinished or history transaction and recovers its study).
/// This is server-side Postgres; CloudKit's no-uniques rule (0065) is an
/// app-store rule and does not apply here.
///
/// `tier` records which product actually paid ('first' | 'repeat'), CHECKed in
/// migration 0007. The desk does NOT enforce the tier-selection rule beyond
/// recording it — it cannot: there are no accounts and no device ids, so
/// "has this device ever had a study" is a question only the device can
/// answer (0082 finding 4, amended by 0083). Idempotency per transaction is
/// the enforcement that is actually possible here, and the recorded tier
/// keeps the ledger honest about what was charged.
///
/// `credit` is the desk-minted opaque token the app holds and presents to
/// `/v1/study/generate`. `generations` counts model calls against that
/// credit, so a leaked credit is bounded (STUDY_GENERATION_CAP) rather than a
/// free inference faucet.
export const studyLedger = pgTable("study_ledger", {
  transactionId: text("transaction_id").primaryKey(),
  productId: text("product_id").notNull(),
  tier: text("tier").notNull(), // first | repeat
  credit: text("credit").notNull(),
  generations: integer("generations").notNull().default(0),
  issuedAt: timestamp("issued_at", { withTimezone: true }).notNull().defaultNow(),
});

export type Ledger = ReturnType<typeof makeLedger>;

export function makeDb(databaseUrl: string): NodePgDatabase {
  const pool = new pg.Pool({ connectionString: databaseUrl });
  return drizzle(pool);
}

export function makeLedger(db: NodePgDatabase) {
  return {
    find(originalTransactionId: string) {
      return db
        .select()
        .from(entitlements)
        .where(eq(entitlements.originalTransactionId, originalTransactionId))
        .then((rows) => rows[0] ?? null);
    },

    async upsert(row: {
      originalTransactionId: string;
      keyHash: string;
      productId: string;
      expiresAt: Date;
    }) {
      const now = new Date();
      await db
        .insert(entitlements)
        .values(row)
        .onConflictDoUpdate({
          target: entitlements.originalTransactionId,
          set: {
            keyHash: row.keyHash,
            productId: row.productId,
            expiresAt: row.expiresAt,
            // 0053 — `issued_at` moves with each minting, so it means "when the
            // key you are holding was issued", not "when this subscription first
            // appeared". The pilot's one-key-per-week rule reads it; leaving it
            // pinned to the first issuance would make that rule permanently true
            // after week one and silently stop rate limiting anything.
            issuedAt: now,
            updatedAt: now,
          },
        });
    },

    async clearKey(originalTransactionId: string) {
      await db
        .update(entitlements)
        .set({ keyHash: null, updatedAt: new Date() })
        .where(eq(entitlements.originalTransactionId, originalTransactionId));
    },

    /// Rows whose subscription lapsed more than `graceDays` ago and still hold
    /// a key — the prune candidates.
    lapsedWithKey(now: Date, graceDays: number) {
      const cutoff = new Date(now.getTime() - graceDays * 86_400_000);
      return db
        .select()
        .from(entitlements)
        .where(
          and(
            lt(entitlements.expiresAt, cutoff),
            sql`${entitlements.keyHash} is not null`,
          ),
        );
    },

    async audit(kind: string, originalTransactionId: string) {
      await db.insert(auditEvents).values({ kind, originalTransactionId });
    },

    /// Record a finish ping (0063). Idempotent on `(id, week)`: a device that
    /// settles a week, fails to reach us, and re-sends on the next wake must
    /// leave one row, not two. The later outcome wins — a week can go from
    /// `failed` to `produced` via the Diagnostics "Try again", and the current
    /// answer is the true one.
    async recordReceipt(row: {
      originalTransactionId: string;
      week: string;
      outcome: string;
      errorCode: string | null;
    }) {
      await db
        .insert(reviewReceipts)
        .values(row)
        .onConflictDoUpdate({
          target: [reviewReceipts.originalTransactionId, reviewReceipts.week],
          set: { outcome: row.outcome, errorCode: row.errorCode },
        });
    },

    /// The sweep's raw input: every live subscription, with whether it renewed
    /// recently (the start ping) and its most recent receipt (the finish ping).
    ///
    /// Deliberately window-based rather than keyed on a specific week. The
    /// device's `week` is its own local close key, which this server cannot
    /// recompute without inheriting its timezone and DST — so "did a receipt
    /// arrive in the last `windowDays`" is the question that is actually
    /// answerable, and it is the same question anyway.
    /// Written as one raw statement with `DISTINCT ON` rather than as two
    /// correlated subqueries in the select list. The correlated version was
    /// written first, and it silently did not correlate: every subscription
    /// came back carrying the *first* receipt in the table, so a sweep over a
    /// fleet where anybody had reported called the whole fleet healthy. Caught
    /// by `test/delivery-sweep-pg.ts`, which is the only test that runs this
    /// against real SQL — the vitest fakes necessarily reimplement it.
    async deliveryRoll(now: Date, windowDays: number, heartbeatDays: number) {
      const settledSince = new Date(now.getTime() - windowDays * 86_400_000);
      const wokeSince = new Date(now.getTime() - heartbeatDays * 86_400_000);
      const result = await db.execute<{
        original_transaction_id: string;
        woke: boolean;
        outcome: string | null;
        error_code: string | null;
      }>(sql`
        select e.original_transaction_id,
               e.issued_at > ${wokeSince} as woke,
               r.outcome,
               r.error_code
        from ${entitlements} e
        left join (
          select distinct on (original_transaction_id)
                 original_transaction_id, outcome, error_code
          from ${reviewReceipts}
          where received_on >= ${settledSince}
          order by original_transaction_id, week desc
        ) r on r.original_transaction_id = e.original_transaction_id
        -- Live subscriptions only. A lapsed subscriber is owed nothing, so a
        -- silent one is not a delinquency — counting them would make the alert
        -- grow with churn and mean nothing.
        where e.expires_at > ${now}
      `);
      return result.rows.map((r) => ({
        originalTransactionId: r.original_transaction_id,
        woke: r.woke,
        outcome: r.outcome,
        errorCode: r.error_code,
      }));
    },

    // ---- The study ledger (WP4) ----

    findStudy(transactionId: string) {
      return db
        .select()
        .from(studyLedger)
        .where(eq(studyLedger.transactionId, transactionId))
        .then((rows) => rows[0] ?? null);
    },

    findStudyByCredit(credit: string) {
      return db
        .select()
        .from(studyLedger)
        .where(eq(studyLedger.credit, credit))
        .then((rows) => rows[0] ?? null);
    },

    /// Insert-if-absent, then read back. `onConflictDoNothing` + re-find is
    /// what makes two racing provisions of the same transaction converge on
    /// ONE row and one credit — the primary key wins the race, and the loser
    /// returns the winner's credit rather than a 500.
    async insertStudy(row: {
      transactionId: string;
      productId: string;
      tier: string;
      credit: string;
    }) {
      await db.insert(studyLedger).values(row).onConflictDoNothing();
      const stored = await db
        .select()
        .from(studyLedger)
        .where(eq(studyLedger.transactionId, row.transactionId))
        .then((rows) => rows[0] ?? null);
      if (stored == null) throw new Error("study ledger insert vanished");
      return stored;
    },

    /// Count one generate call against a credit; returns the NEW count. Read
    /// and increment in one statement so concurrent calls cannot both see the
    /// cap's last slot.
    async bumpStudyGenerations(transactionId: string): Promise<number> {
      const rows = await db
        .update(studyLedger)
        .set({ generations: sql`${studyLedger.generations} + 1` })
        .where(eq(studyLedger.transactionId, transactionId))
        .returning({ generations: studyLedger.generations });
      return rows[0]?.generations ?? 0;
    },

    /// Drop receipts past the retention window. The ledger is operational, not
    /// archival: it exists to answer "is delivery healthy *now*", and a row
    /// older than a quarter answers nothing anybody is asking.
    async pruneReceipts(now: Date, weeks: number): Promise<number> {
      const cutoff = new Date(now.getTime() - weeks * 7 * 86_400_000);
      const gone = await db
        .delete(reviewReceipts)
        .where(lt(reviewReceipts.receivedOn, cutoff.toISOString().slice(0, 10)))
        .returning({ week: reviewReceipts.week });
      return gone.length;
    },
  };
}
