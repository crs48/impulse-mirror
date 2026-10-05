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

/** One row of the app's export. Everything past `app` is tolerated as absent,
 * so a file from any schema the app has shipped still imports. */
const ExportRowSchema = z.object({
  timestamp: z.string(),
  app: z.string(),
  /** Schema 7: the frozen catalog key, stable across a rename. */
  appKey: z.string().nullish(),
  text: z.string().nullish(),
  /** Schema 7 made this total ("none" for a reach with no words). */
  inputMethod: z.string().nullish(),
  wordCount: z.number().optional(),
  trigger: z.string().optional(),
  event: z.string().optional(),
  /** Schema 7: did a reflection surface appear, or did the app slide open. */
  intercepted: z.boolean().optional(),
  /** Schema 7: does this row count as a reach (`MirrorStats.uncounted`)?
   * Absent in schema 6 and older, where every exported row carried words. */
  counted: z.boolean().optional(),
  id: z.string().optional(),
});

/** The app's own export (ReflectionsExport.swift), for the studio's importer.
 *
 * Both array keys are accepted, and exactly one is present in any real file:
 * schema 7 renamed `reflections` to `reaches` when the export stopped being
 * reflection-centric. Older files on disk still import — the studio is a door
 * for whatever JSON a user has kept, not only for the current build's. */
export const ReflectionsExportSchema = z.object({
  schemaVersion: z.number(),
  exportedAt: z.string().optional(),
  reaches: z.array(ExportRowSchema).optional(),
  reflections: z.array(ExportRowSchema).optional(),
}).refine((p) => p.reaches !== undefined || p.reflections !== undefined, {
  message: "expected `reaches` (schema 7 and later) or `reflections` (schema 6 and earlier)",
});

export type ReflectionsExport = z.infer<typeof ReflectionsExportSchema>;

/** The rows of an export, whichever key this file's schema used. */
export function exportRows(
  payload: ReflectionsExport,
): z.infer<typeof ExportRowSchema>[] {
  return payload.reaches ?? payload.reflections ?? [];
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
