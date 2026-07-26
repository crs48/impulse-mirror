import { and, eq, sql } from "drizzle-orm";
import {
  check, date, integer, pgTable, serial, text,
} from "drizzle-orm/pg-core";
import type { NodePgDatabase } from "drizzle-orm/node-postgres";
import { z } from "zod";

/// The research corpus (0052). Note what is ABSENT: no device id, no install
/// uuid, no `original_transaction_id`, no IP, no exact timestamp. There is no
/// column by which a row could be joined to `entitlements`, which is what makes
/// Apple's "Data Not Linked to You" defensible rather than aspirational.
///
/// The closed vocabularies are enforced by CHECK constraints in the database, not
/// only by the client, so a client bug or a forged request cannot widen them into
/// free text. That is the same bet `REDACT_PATHS` makes in log.ts: a privacy
/// property worth having is a privacy property worth enforcing twice.

/// Every reason the app can report — mirrors `CanonicalReason.catalog` plus
/// `none`. Kept as a literal tuple so zod and the CHECK constraint share it.
export const REASON_CODES = [
  "bored", "seeking", "habit", "avoidance", "lonely", "anxious", "tired",
  "connect", "desire", "notification", "break", "checking", "other", "none",
] as const;

/// Mirrors `AppCode` — the 33 shipped apps plus `other`.
export const APP_CODES = [
  "instagram", "tiktok", "x", "reddit", "facebook", "threads", "snapchat",
  "pinterest", "linkedin", "tumblr", "bereal", "youtube", "netflix", "twitch",
  "disney", "hulu", "spotify", "whatsapp", "messenger", "telegram", "discord",
  "slack", "imessage", "applenews", "substack", "medium", "amazon", "ebay",
  "temu", "shein", "tinder", "hinge", "bumble", "other",
] as const;

/// "unknown" = the client did not collect decision timing (the 0045 Reach/Open
/// model records none). Honest absence, never a fabricated bucket; see the app's
/// `Deliberation` note and 0052's "Model note".
export const DELIBERATIONS = ["quick", "considered", "long", "unknown"] as const;
export const PLATFORMS = ["iOS", "macOS"] as const;

/// Dating apps are withheld from the publish path (see `publishableViews`): a
/// published inference of the form "people reach for <dating app> when lonely"
/// is an Art. 9 inference about sex life, a different special category from the
/// mood question 0052 analysed. They are stored but not published until that is
/// settled — mirrors `AppCode.withheldFromPublication`.
export const WITHHELD_APP_CODES = ["tinder", "hinge", "bumble"] as const;

export const contributions = pgTable("contributions", {
  id: serial("id").primaryKey(),
  week: text("week").notNull(),
  appVersion: text("app_version").notNull(),
  platform: text("platform").notNull(),
  // Date, not timestamp: the arrival *time* would partly reconstruct the
  // foreground moment we went to the trouble of not sending.
  receivedOn: date("received_on").notNull().defaultNow(),
});

export const cells = pgTable(
  "cells",
  {
    id: serial("id").primaryKey(),
    contributionId: integer("contribution_id")
      .notNull()
      .references(() => contributions.id, { onDelete: "cascade" }),
    appCode: text("app_code").notNull(),
    reasonCode: text("reason_code").notNull(),
    hour: integer("hour").notNull(),
    reaches: integer("reaches").notNull(),
    opens: integer("opens").notNull(),
    deliberation: text("deliberation").notNull(),
  },
  (t) => [
    check("cells_hour_range", sql`${t.hour} between 0 and 23`),
    check("cells_reaches_positive", sql`${t.reaches} > 0`),
    check("cells_opens_sane", sql`${t.opens} >= 0 and ${t.opens} <= ${t.reaches}`),
  ],
);

/// The wire shape. `strict()` everywhere: an unknown key is a rejected request,
/// not a silently-dropped one — if a future client starts sending a field we did
/// not agree to, we want a 400, not a quiet write.
export const cellSchema = z
  .object({
    app: z.enum(APP_CODES),
    reason: z.enum(REASON_CODES),
    hour: z.number().int().min(0).max(23),
    reaches: z.number().int().positive().max(10_000),
    opens: z.number().int().min(0).max(10_000),
    deliberation: z.enum(DELIBERATIONS),
  })
  .strict()
  .refine((c) => c.opens <= c.reaches, { message: "opens cannot exceed reaches" });

export const payloadSchema = z
  .object({
    schema: z.literal(1),
    // "2026-W30" and nothing else — a date would be finer than we collect.
    week: z.string().regex(/^\d{4}-W\d{2}$/),
    appVersion: z.string().min(1).max(32),
    platform: z.enum(PLATFORMS),
    // Bounded so one request cannot be used to bulk-load the corpus.
    cells: z.array(cellSchema).min(1).max(2_000),
  })
  .strict();

export type Payload = z.infer<typeof payloadSchema>;
export type Corpus = ReturnType<typeof makeCorpus>;

export function makeCorpus(db: NodePgDatabase) {
  return {
    /// Insert one contribution and its cells in a single transaction, so a
    /// partial week can never be published.
    async record(payload: Payload): Promise<number> {
      return db.transaction(async (tx) => {
        const [row] = await tx
          .insert(contributions)
          .values({
            week: payload.week,
            appVersion: payload.appVersion,
            platform: payload.platform,
          })
          .returning({ id: contributions.id });
        await tx.insert(cells).values(
          payload.cells.map((c) => ({
            contributionId: row!.id,
            appCode: c.app,
            reasonCode: c.reason,
            hour: c.hour,
            reaches: c.reaches,
            opens: c.opens,
            deliberation: c.deliberation,
          })),
        );
        return row!.id;
      });
    },

    /// How many contributions arrived today for a given week+platform.
    ///
    /// The abuse posture, stated plainly: `/v1/contribute` is unauthenticated by
    /// design — requiring a credential would mean issuing one, and an issued
    /// credential is an identifier. So the corpus IS publicly writable, and the
    /// defences are necessarily statistical rather than cryptographic: a per-IP
    /// rate limit at the edge (never logged, only counted), the CHECK constraints
    /// above, the k-anonymity publish gate, and this counter for spotting a flood
    /// after the fact.
    async countToday(week: string, platform: string): Promise<number> {
      const rows = await db
        .select({ n: sql<number>`count(*)::int` })
        .from(contributions)
        .where(
          and(
            eq(contributions.week, week),
            eq(contributions.platform, platform),
            sql`${contributions.receivedOn} = current_date`,
          ),
        );
      return rows[0]?.n ?? 0;
    },
  };
}
