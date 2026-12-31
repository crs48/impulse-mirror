// zod at the wire boundary (0058).
//
// The model's response is the one thing in this pipeline we do not control, and
// the old `decodeReview` checked two fields by hand and trusted the rest. Parse
// it instead. The schema mirrors OpenRouterClient.reviewSchema, and
// test/schemas.test.ts asserts it accepts the decoded-review golden that
// DocumentGoldenTests writes from Swift — so a schema change on the Swift side
// shows up here rather than as a runtime surprise.

import { z } from "zod";
import { ARCHETYPES, CARD_KINDS, type ReachRow } from "./types.ts";

export const CardCopySchema = z.object({
  kind: z.enum(CARD_KINDS),
  title: z.string(),
  caption: z.string(),
});

/**
 * The up-to-3 section cap is applied here rather than in the JSON schema,
 * because Anthropic's structured-output dialect rejects `maxItems`.
 */
export const WeeklyReviewSchema = z.object({
  headline: z.string(),
  changed: z.array(z.string()).default([]).transform((a) => a.slice(0, 3)),
  steady: z.array(z.string()).default([]).transform((a) => a.slice(0, 3)),
  noticing: z.string(),
  cards: z.array(CardCopySchema).optional(),
  archetype: z.enum(ARCHETYPES).optional(),
});

export const AppWeekSchema = z.object({
  app: z.string(),
  reaches: z.number(),
  comparison: z.string().nullish(),
  peakHour: z.number().nullish(),
});

export const WeeklyDigestSchema = z.object({
  weekEnding: z.string(),
  firstWeek: z.boolean(),
  lastHeadline: z.string().nullish(),
  apps: z.array(AppWeekSchema),
  hourHistogram: z.array(z.number()).length(24),
  reachLog: z.array(z.string()).optional(),
});

/** A reach in the app's export since schema 9 (0094). `time` is the phone's own
 * clock time with its distance from UTC. */
const ReachSchema = z.object({
  time: z.string(),
  app: z.string(),
  reflection: z.string().nullable(),
});

/** A row up to schema 8: a reach or a note, in UTC. Nothing past `app` is
 * required, so every file with a `schemaVersion` still imports. */
const OldRowSchema = z.object({
  timestamp: z.string(),
  app: z.string(),
  text: z.string().nullish(),
  trigger: z.string().optional(),
  /** Schemas 7 and 8 only: is this row a reach? */
  counted: z.boolean().optional(),
});

/** The app's own export (ReflectionsExport.swift), for the studio's importer,
 * which takes the older files a user has kept, not only the current build's.
 * `reflections` is what schema 6 and earlier called the rows. */
export const ReflectionsExportSchema = z.object({
  schemaVersion: z.number(),
  reaches: z.array(z.union([ReachSchema, OldRowSchema])).optional(),
  reflections: z.array(OldRowSchema).optional(),
}).refine((p) => p.reaches !== undefined || p.reflections !== undefined, {
  message: "expected `reaches` (schema 7 and later) or `reflections` (schema 6 and earlier)",
});

export type ReflectionsExport = z.infer<typeof ReflectionsExportSchema>;

/** One reach out of an export. */
export interface ExportRow {
  /** Calendar fields on a synthetic UTC axis. Read with UTC getters only. */
  wallTime: Date;
  app: string;
  /** Empty when they gave no reason, which is most of a real week. */
  words: string;
}

/** What the older schemas called journaling and after-closing notes. */
const NOTES = ["self-started", "after closing"];

/** The reaches of an export, the same whichever schema it is. Notes are left
 * out: they are second rows about an open that has its own. */
export function exportRows(payload: ReflectionsExport): ExportRow[] {
  return (payload.reaches ?? payload.reflections ?? []).flatMap((row) => {
    if ("time" in row) {
      // A valid hour on the phone can be in a DST gap on the importing
      // computer. Interpret the clock fields without applying either offset.
      const wallTime = new Date(row.time.slice(0, 19) + "Z");
      return [{ wallTime, app: row.app, words: row.reflection ?? "" }];
    }
    const isReach = row.counted ?? !NOTES.includes(row.trigger ?? "");
    if (!isReach) return [];
    // Old files only supply an instant. Preserve the lab's local clock
    // reading at that instant, including the offset in effect on that date.
    const instant = new Date(row.timestamp);
    const wallTime = new Date(instant.getTime() - instant.getTimezoneOffset() * 60_000);
    return [{ wallTime, app: row.app, words: row.text ?? "" }];
  });
}

/**
 * The app's own export, sliced to a week. Rows outside the window become the
 * prior counts, which is the only honest way to produce comparison strings for
 * a real week: they are counted, not assumed.
 */
export function rowsFromExport(
  payload: ReflectionsExport,
  weekEnding: string,
): { rows: ReachRow[]; priorCounts: Record<string, number> } {
  // Use half-open calendar weeks on the same axis as the rows. A local
  // week can be 167 or 169 hours when this computer changes clocks.
  const day = 86_400_000;
  const end = Date.parse(`${weekEnding}T00:00:00Z`) + day;
  const start = end - 7 * day;
  const priorStart = start - 7 * day;
  const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

  const rows: ReachRow[] = [];
  const priorCounts: Record<string, number> = Object.create(null);
  for (const { wallTime, app, words } of exportRows(payload)) {
    const at = wallTime.getTime();
    if (!(at >= priorStart && at < end)) continue;
    if (at < start) {
      priorCounts[app] = (priorCounts[app] ?? 0) + 1;
      continue;
    }
    rows.push({
      day: WEEKDAYS[wallTime.getUTCDay()] ?? "Mon",
      hour: wallTime.getUTCHours(),
      minute: wallTime.getUTCMinutes(),
      app,
      words,
    });
  }
  return { rows, priorCounts };
}

export const CatalogSchema = z.object({
  data: z.array(z.object({
    id: z.string(),
    name: z.string().nullish(),
    pricing: z.object({
      prompt: z.string().nullish(),
      completion: z.string().nullish(),
    }).nullish(),
    context_length: z.number().nullish(),
    supported_parameters: z.array(z.string()).nullish(),
  })),
});

export const CompletionSchema = z.object({
  choices: z.array(z.object({
    message: z.object({ content: z.string().nullish() }),
    finish_reason: z.string().nullish(),
  })),
  usage: z.object({
    prompt_tokens: z.number().nullish(),
    completion_tokens: z.number().nullish(),
    completion_tokens_details: z.object({
      reasoning_tokens: z.number().nullish(),
    }).nullish(),
    cost: z.number().nullish(),
  }).nullish(),
});

/**
 * Whatever a persisted store blob turns out to be, it is not trustworthy: it
 * was written by an older version of this page. Validate on rehydration rather
 * than letting a stale shape crash the app on load.
 */
export function safeParse<T>(schema: z.ZodType<T>, value: unknown): T | null {
  const result = schema.safeParse(value);
  return result.success ? result.data : null;
}
