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

/// Mirrors `AppCode` — the 221 shipped apps plus `other` (0061; was 33).
/// One code per app, no buckets: see ResearchPayload.swift for why, and
/// RESEARCH_METHODOLOGY.md for the consequence (the published slice is the
/// popular head of the catalog, not everything tracked).
export const APP_CODES = [
  "instagram", "tiktok", "x", "reddit", "facebook", "threads", "snapchat",
  "pinterest", "linkedin", "tumblr", "bereal", "nextdoor", "quora",
  "rednote", "bluesky", "mastodon", "youtube", "netflix", "twitch",
  "disney", "hulu", "vimeo", "appletv", "primevideo", "max", "crunchyroll",
  "plex", "peacock", "paramount", "kick", "tubi", "spotify", "applemusic",
  "soundcloud", "audible", "overcast", "tidal", "pandora", "youtubemusic",
  "pocketcasts", "amazonmusic", "whatsapp", "messenger", "telegram",
  "discord", "slack", "imessage", "signal", "viber", "teams", "wechat",
  "line", "kakaotalk", "groupme", "gmail", "outlook", "spark",
  "protonmail", "yahoomail", "fastmail", "applemail", "superhuman", "hey",
  "chatgpt", "claude", "gemini", "grok", "perplexity", "copilot",
  "deepseek", "metaai", "characterai", "replika", "applenews", "substack",
  "medium", "pocket", "applebooks", "nyt", "bbcnews", "flipboard",
  "feedly", "kindle", "wikipedia", "washingtonpost", "theguardian",
  "libby", "googlenews", "cnn", "reuters", "apnews", "bloomberg", "wsj",
  "financialtimes", "npr", "aljazeera", "skynews", "groundnews",
  "smartnews", "newsbreak", "foxnews", "newsmax", "msnbc", "politico",
  "thehill", "clashofclans", "wordswithfriends", "roblox", "minecraft",
  "candycrushsaga", "royalmatch", "monopolygo", "coinmaster",
  "gardenscapes", "homescapes", "toonblast", "township", "hayday",
  "clashroyale", "brawlstars", "pokémongo", "genshinimpact",
  "honkaistarrail", "marvelsnap", "dicedreams", "solitairegrandharvest",
  "bingoblitz", "8ballpool", "chesscom", "nytgames", "subwaysurfers",
  "fortnite", "callofdutymobile", "pubgmobile", "freefire", "amongus",
  "amazon", "ebay", "temu", "shein", "walmart", "etsy", "target",
  "aliexpress", "poshmark", "depop", "vinted", "mercari", "stockx", "asos",
  "zara", "hm", "bestbuy", "costco", "wayfair", "sephora", "venmo",
  "paypal", "cashapp", "coinbase", "robinhood", "revolut", "binance",
  "cryptocom", "webull", "etrade", "fidelity", "monzo", "espn", "nba",
  "nfl", "theathletic", "bleacherreport", "sofascore", "fotmob",
  "thescore", "draftkings", "fanduel", "bet365", "stake", "betmgm",
  "caesars", "espnbet", "fanatics", "prizepicks", "underdog", "sleeper",
  "polymarket", "kalshi", "tinder", "hinge", "bumble", "grindr", "okcupid",
  "match", "feeld", "raya", "coffeemeetsbagel", "happn", "scruff",
  "duolingo", "strava", "myfitnesspal", "applefitness", "finch",
  "doordash", "ubereats", "deliveroo", "instacart", "justeat", "grubhub",
  "postmates", "seamless", "wolt", "zomato", "swiggy", "starbucks",
  "zillow", "redfin", "rightmove", "autotrader", "other",
] as const;

/// Mirrors `CategoryCode`. Sent on every cell (0061); for the categories that
/// bucket on device it is the *only* thing sent.
export const CATEGORY_CODES = [
  "social", "video", "music", "messaging", "mail", "ai", "news", "games",
  "shopping", "finance", "sports", "gambling", "dating", "habit", "delivery",
  "browsing", "other",
] as const;

export const PLATFORMS = ["iOS", "macOS"] as const;

/// Nothing is withheld at publish time any more (0061), because nothing
/// sensitive arrives to withhold.
///
/// This used to be a hand-maintained list of dating app codes, filtered out of
/// the publishable views on the reasoning that "people reach for <dating app>
/// at 11pm" borders an Art. 9 inference. That reasoning does not survive
/// contact with what publication actually is: a view gated at >= 50 distinct
/// contributions over >= 4 weeks, built from rows carrying no identifier of any
/// kind, is aggregate statistics rather than personal data, and Art. 9 has
/// nothing to attach to.
///
/// The real exposure was always the single weekly payload, and the client now
/// closes it directly: `CategoryCode.bucketsOnDevice` means a dating or news
/// app is reported as its category and never as itself. The specific app does
/// not leave the phone, so there is nothing here to keep a list about — which
/// also retires a list that had to be edited by hand every time the catalog
/// grew, and had already gone stale once.
export const WITHHELD_APP_CODES = [] as const;

export const contributions = pgTable("contributions", {
  id: serial("id").primaryKey(),
  week: text("week").notNull(),
  appVersion: text("app_version").notNull(),
  platform: text("platform").notNull(),
  // Date, not timestamp: the arrival *time* would partly reconstruct the
  // foreground moment we went to the trouble of not sending.
  receivedOn: date("received_on").notNull().defaultNow(),
});

// 0054: the placeholder dimensions (`reason_code`, always "none";
// `deliberation`, always "quick") and the `opens` count are gone — the corpus
// carries only what the app measures: app x hour x reaches.
export const cells = pgTable(
  "cells",
  {
    id: serial("id").primaryKey(),
    contributionId: integer("contribution_id")
      .notNull()
      .references(() => contributions.id, { onDelete: "cascade" }),
    appCode: text("app_code"),
    categoryCode: text("category_code").notNull(),
    hour: integer("hour").notNull(),
    reaches: integer("reaches").notNull(),
  },
  (t) => [
    check("cells_hour_range", sql`${t.hour} between 0 and 23`),
    check("cells_reaches_positive", sql`${t.reaches} > 0`),
  ],
);

/// The wire shape. `strict()` everywhere: an unknown key is a rejected request,
/// not a silently-dropped one — if a future client starts sending a field we did
/// not agree to, we want a 400, not a quiet write.
export const cellSchema = z
  .object({
    // Absent for a category that buckets on device — that is the design, not
    // a client bug, so it is optional rather than nullable-and-rejected.
    app: z.enum(APP_CODES).optional(),
    category: z.enum(CATEGORY_CODES),
    hour: z.number().int().min(0).max(23),
    reaches: z.number().int().positive().max(10_000),
  })
  .strict();

export const payloadSchema = z
  .object({
    // 2 since 0054 (cells slimmed to app x hour x reaches). Schema-1 payloads
    // from stale builds are rejected, not coerced — both known clients updated.
    schema: z.literal(4),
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
            appCode: c.app ?? null,
            categoryCode: c.category,
            hour: c.hour,
            reaches: c.reaches,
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
