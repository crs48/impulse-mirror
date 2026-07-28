import { drizzle, type NodePgDatabase } from "drizzle-orm/node-postgres";
import { and, eq, lt, sql } from "drizzle-orm";
import { pgTable, serial, text, timestamp } from "drizzle-orm/pg-core";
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
  };
}
