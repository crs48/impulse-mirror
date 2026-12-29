// zod at the wire boundary (0058).
//
// The model's response is the one thing in this pipeline we do not control, and
// the old `decodeReview` checked two fields by hand and trusted the rest. Parse
// it instead. The schema mirrors OpenRouterClient.reviewSchema, and
// test/schemas.test.ts asserts it accepts the decoded-review golden that
// DocumentGoldenTests writes from Swift — so a schema change on the Swift side
// shows up here rather than as a runtime surprise.

import { z } from "zod";
import { ARCHETYPES, CARD_KINDS } from "./types.ts";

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
  /** Read it with the local getters: `getHours()` is the hour to use. */
  at: Date;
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
      // Without the distance from UTC, so that this machine's getters give the
      // phone's clock time in whatever time zone the lab runs.
      const at = new Date(row.time.slice(0, "2026-12-20T18:30:00".length));
      return [{ at, app: row.app, words: row.reflection ?? "" }];
    }
    const isReach = row.counted ?? !NOTES.includes(row.trigger ?? "");
    return isReach ? [{ at: new Date(row.timestamp), app: row.app, words: row.text ?? "" }] : [];
  });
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
