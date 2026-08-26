// The v2 study desk contract (0080 finding 3, 0083 WP0): the section-question
// wire shapes for the one weekly generate call. The model's answers are IDS
// INTO DATA THE DEVICE ALREADY HOLDS, never text — a malformed answer can
// misrank a quote but cannot inject a sentence. Each answer kind is validated
// independently; one invalid answer rejects that answer, not the call.
//
// TAXONOMY_IDS mirrors Packs/taxonomy.json — the single source of truth. The
// sync test (test/study-contracts.test.ts) fails the build if they drift.
// Gate D2 (0083): there is no turnback question and never will be a
// turnback answer. Gate D5: seven families.

import { z } from "zod";

export const FAMILY_IDS = [
  "social_feed",
  "video",
  "dating",
  "llm",
  "messaging",
  "email",
  "games",
] as const;

/** Mirror of Packs/taxonomy.json (core + every family extra + reserved). */
export const TAXONOMY_IDS = [
  // core
  "gap", "avoid", "share", "alone", "check", "blank",
  // social_feed
  "status", "close_friends", "create",
  // video
  "one_more", "learn",
  // dating
  "replies", "validation", "intent",
  // llm
  "unblock", "stall", "think", "company",
  // messaging
  "reply_anxiety", "poke",
  // email
  "triage", "inbox_identity",
  // games
  "escape", "one_more_run",
  // reserved: counts toward totals, never enters a sentence
  "unclassified",
] as const;

export const clusterId = z.enum(TAXONOMY_IDS);

const uuid = z.string().uuid();

/** classify: every submitted reflection id gets exactly one taxonomy id.
 * The model may (and must, when unsure) choose "unclassified" — a
 * constrained model given only wrong options picks the least-wrong one,
 * so uncertainty needs a first-class member (0078 research). */
export const classifyAnswer = z
  .object({
    kind: z.literal("classify"),
    assignments: z
      .array(
        z.object({ reflection_id: uuid, cluster_id: clusterId }).strict()
      )
      .min(1),
  })
  .strict();

/** piles: presentation-only sub-groups. name must be a verbatim fragment of a
 * member reflection — the DEVICE enforces that (it holds the text; we do not),
 * a failing pile dissolves into its parent cluster. */
export const pilesAnswer = z
  .object({
    kind: z.literal("piles"),
    piles: z
      .array(
        z
          .object({
            id: z.string().regex(/^[a-z0-9][a-z0-9_-]*$/),
            parent_cluster_id: clusterId.exclude(["unclassified"]),
            name: z.string().min(1).max(48),
            reflection_ids: z.array(uuid).min(2),
          })
          .strict()
      )
      .max(24),
  })
  .strict();

/** quotes: ids only. top is the week's ≤3 (the user picks the share-card
 * title from these — gate D3); per_cluster is ≤2 each. The device excludes
 * buttons-method reflections from the eligible set before asking (0071). */
export const quotesAnswer = z
  .object({
    kind: z.literal("quotes"),
    top: z.array(uuid).max(3),
    per_cluster: z.record(clusterId.exclude(["unclassified"]), z.array(uuid).max(2)),
  })
  .strict();

export const studyAnswer = z.discriminatedUnion("kind", [
  classifyAnswer,
  pilesAnswer,
  quotesAnswer,
]);

export type StudyAnswer = z.infer<typeof studyAnswer>;
export type ClassifyAnswer = z.infer<typeof classifyAnswer>;
export type PilesAnswer = z.infer<typeof pilesAnswer>;
export type QuotesAnswer = z.infer<typeof quotesAnswer>;

/** The request the app sends: one call, several questions, each carrying only
 * the slice that question needs. Reflections travel as (id, text) pairs; the
 * response never echoes text back. */
export const studyQuestionRequest = z
  .object({
    schema: z.literal(1),
    family: z.enum(FAMILY_IDS),
    questions: z
      .array(
        z
          .object({
            kind: z.enum(["classify", "piles", "quotes"]),
            reflections: z
              .array(z.object({ id: uuid, text: z.string().min(1).max(4000) }).strict())
              .min(1),
          })
          .strict()
      )
      .min(1)
      .max(3),
  })
  .strict();

export type StudyQuestionRequest = z.infer<typeof studyQuestionRequest>;
