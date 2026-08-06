import { check, date, pgTable, serial, text } from "drizzle-orm/pg-core";
import { and, eq, sql } from "drizzle-orm";
import type { NodePgDatabase } from "drizzle-orm/node-postgres";
import { z } from "zod";

/// App requests (0065): the one place a user's own words reach this server.
///
/// Everything here is shaped by that sentence. Note what is ABSENT, in the same
/// spirit as `corpus.ts`: no device id, no install uuid, no
/// `original_transaction_id`, no IP, no exact timestamp, and no email. There is
/// no column by which a row could be joined to `entitlements`, and nothing that
/// could answer "who asked for this" — only "how many asked".
///
/// The name is bounded and charset-constrained **in the database as well as in
/// the client**. That is the same bet `corpus.ts` makes with its closed
/// vocabularies: an unauthenticated free-text column that accepts anything is a
/// place to store anything, and a privacy property worth having is a property
/// worth enforcing twice.

export const PLATFORMS = ["iOS", "macOS"] as const;

/// Where a request stands. Nothing here is ever sent back to the app — the app
/// answers a requester from its own shipped wishlist, which is a fact about the
/// *app* rather than about the request, and needs no lookup. This column is for
/// whoever is working the queue.
export const STATUSES = ["new", "queued", "shipped", "declined"] as const;

export const appRequests = pgTable(
  "app_requests",
  {
    id: serial("id").primaryKey(),
    name: text("name").notNull(),
    platform: text("platform").notNull(),
    appVersion: text("app_version").notNull(),
    // Date, not timestamp, exactly as in `contributions`: the arrival *time*
    // would partly reconstruct the moment somebody was staring at a screen.
    receivedOn: date("received_on").notNull().defaultNow(),
    status: text("status").notNull().default("new"),
  },
  (t) => [
    check("app_requests_name_length", sql`char_length(${t.name}) between 1 and 64`),
    // Mirrors AppRequest.normalize on the client: letters, digits, spaces, and
    // the punctuation real app names contain (Disney+, Chess.com, H&M).
    check("app_requests_name_charset", sql`${t.name} ~ '^[[:alnum:] +.&''’!:-]+$'`),
    check("app_requests_platform", sql`${t.platform} in ('iOS', 'macOS')`),
    check("app_requests_status", sql`${t.status} in ('new', 'queued', 'shipped', 'declined')`),
  ],
);

/// The wire shape. `strict()` like the corpus payload: an unknown key is a
/// rejected request rather than a silently-dropped one.
export const requestSchema = z
  .object({
    schema: z.literal(1),
    name: z.string().trim().min(1).max(64),
    platform: z.enum(PLATFORMS),
    appVersion: z.string().min(1).max(32),
  })
  .strict();

export type AppRequestPayload = z.infer<typeof requestSchema>;
export type Requests = ReturnType<typeof makeRequests>;

export function makeRequests(db: NodePgDatabase) {
  return {
    async record(payload: AppRequestPayload): Promise<number> {
      const [row] = await db
        .insert(appRequests)
        .values({
          name: payload.name,
          platform: payload.platform,
          appVersion: payload.appVersion,
        })
        .returning({ id: appRequests.id });
      return row!.id;
    },

    /// How many times this app has been asked for, in any state. The
    /// prioritisation signal: it decides which of the ~76 wishlist scheme hunts
    /// is worth an afternoon.
    async countFor(name: string): Promise<number> {
      const rows = await db
        .select({ n: sql<number>`count(*)::int` })
        .from(appRequests)
        .where(eq(appRequests.name, name));
      return rows[0]?.n ?? 0;
    },

    /// Today's requests, for the daily summary. Returns the count only — names
    /// must never reach a log line.
    async countToday(): Promise<number> {
      const rows = await db
        .select({ n: sql<number>`count(*)::int` })
        .from(appRequests)
        .where(and(sql`${appRequests.receivedOn} = current_date`));
      return rows[0]?.n ?? 0;
    },
  };
}
