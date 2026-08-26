// WP0 pack/fixture validator (0083). Zod mirrors of Packs/Schemas/*, plus the
// cross-file rules JSON Schema cannot express: taxonomy-id membership, pile
// verbatim names, quote eligibility, template slot discipline. Run by
// lab/test/validate-packs.test.ts (the packs-ci gate) — no CLI, vitest is the
// runner. Packs/taxonomy.json is the single source of truth for ids; this
// file derives from it at load time and never hardcodes a cluster id.

import { readFileSync, readdirSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { join, dirname } from "node:path";
import { z } from "zod";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
export const PACKS_DIR = join(ROOT, "Packs");

// ---------------------------------------------------------------------------
// Taxonomy (source of truth)

const taxonomySchema = z.object({
  version: z.literal(1),
  comment: z.string(),
  core: z.array(z.object({ id: z.string(), label: z.string() })).length(6),
  families: z.record(
    z.object({
      extra: z.array(z.object({ id: z.string(), label: z.string() })).max(4),
    })
  ),
  reserved: z.array(z.object({ id: z.string() })),
});

export type Taxonomy = z.infer<typeof taxonomySchema>;

export function loadTaxonomy(): Taxonomy {
  const raw = JSON.parse(readFileSync(join(PACKS_DIR, "taxonomy.json"), "utf8"));
  return taxonomySchema.parse(raw);
}

export const FAMILIES = [
  "social_feed",
  "video",
  "dating",
  "llm",
  "messaging",
  "email",
  "games",
] as const;

/** Cluster ids legal for a family: core + that family's extras (+ overlay extras passed in). */
export function familyClusterIds(
  tax: Taxonomy,
  family: string,
  overlayExtra: string[] = []
): Set<string> {
  const ids = new Set(tax.core.map((c) => c.id));
  for (const e of tax.families[family]?.extra ?? []) ids.add(e.id);
  for (const e of overlayExtra) ids.add(e);
  return ids;
}

// ---------------------------------------------------------------------------
// Copy rules (0071 + 0078 voice lint, mechanical half)

const BANNED_TOKENS = [
  "try to", "consider ", "you should", "great job", "well done", "keep it up",
  "progress", "goal", "improve", // ReviewLint.bannedPhrases
  "addict", "wasted", "doomscroll", "guilty", "shame", "pathetic", "lazy",
  "failure", // ReviewLint.shameVocabulary
  "toxic", " should ", // 0078 additions ("addicted" is covered by "addict")
];

export function copyViolations(text: string): string[] {
  const out: string[] = [];
  const lower = ` ${text.toLowerCase()} `;
  for (const t of BANNED_TOKENS) if (lower.includes(t)) out.push(`banned token "${t.trim()}"`);
  if (text.includes("—")) out.push("em dash");
  if (text.includes(" | ")) out.push("' | ' separator");
  if (text.includes("\n")) out.push("newline");
  return out;
}

// ---------------------------------------------------------------------------
// Templates

const templateSchema = z.object({
  id: z.string().regex(/^[a-z][a-z0-9_.]*$/),
  section: z.string(),
  kind: z.enum(["stat", "chrome"]),
  text: z.string().min(1),
  slots: z.array(z.string().regex(/^[a-z][a-z0-9_]*$/)),
});

const templatesFileSchema = z.object({
  version: z.literal(1),
  comment: z.string(),
  templates: z.array(templateSchema).min(1),
});

export function validateTemplates(): { ids: Set<string>; errors: string[] } {
  const errors: string[] = [];
  const raw = JSON.parse(
    readFileSync(join(PACKS_DIR, "Templates", "templates.json"), "utf8")
  );
  const parsed = templatesFileSchema.parse(raw);
  const ids = new Set<string>();
  for (const t of parsed.templates) {
    if (ids.has(t.id)) errors.push(`${t.id}: duplicate id`);
    ids.add(t.id);
    const found = new Set(
      // Group 1 always exists for a match; the assertion satisfies
      // noUncheckedIndexedAccess without a phantom-undefined branch.
      [...t.text.matchAll(/\{([a-z][a-z0-9_]*)\}/g)].map((m) => m[1]!)
    );
    const declared = new Set(t.slots);
    for (const s of found) if (!declared.has(s)) errors.push(`${t.id}: undeclared slot {${s}}`);
    for (const s of declared) if (!found.has(s)) errors.push(`${t.id}: unused slot ${s}`);
    if (t.kind === "stat" && t.slots.length === 0)
      errors.push(`${t.id}: stat template with no slots (number-or-quote rule)`);
    for (const v of copyViolations(t.text)) errors.push(`${t.id}: ${v}`);
  }
  return { ids, errors };
}

// ---------------------------------------------------------------------------
// Packs (families + overlays). Zero pack files is legal until WP1 lands.

const slotText = z.string().min(1).max(200);
const baselineQuestion = z.object({
  id: z.string().regex(/^[a-z][a-z0-9_]*$/),
  text: slotText,
});

export const familyPackSchema = z.object({
  kind: z.literal("family"),
  id: z.enum(FAMILIES),
  label: slotText,
  picker_subtitle_pattern: slotText,
  week_is_about: slotText.optional(),
  prompt: slotText,
  baseline_questions: z.array(baselineQuestion).length(3),
  taxonomy_extra: z.array(z.string()).max(4),
  report: z.object({ frame_line: slotText.optional() }).strict().optional(),
  // WP3 flag 2 amendment: the pack supplies the {sharper} door wording per
  // cluster; ids are validated against the family scope in validatePackObject.
  sharper_questions: z.record(slotText).optional(),
}).strict();

export const overlaySchema = z.object({
  kind: z.literal("overlay"),
  id: z.string().regex(/^[a-z][a-z0-9_]*$/),
  family: z.enum(FAMILIES),
  noun: z
    .object({
      app: z.string().min(1).max(40),
      open: z.string().max(20).optional(),
      session: z.string().max(20).optional(),
      feed: z.string().max(20).optional(),
    })
    .strict(),
  picker_subtitle: slotText,
  prompt: slotText.optional(),
  baseline_swaps: z
    .array(
      z.object({
        replaces: z.string().regex(/^[a-z][a-z0-9_]*$/),
        question: baselineQuestion,
      }).strict()
    )
    .max(3)
    .optional(),
  taxonomy_extra: z.array(z.string()).max(2).optional(),
  icon_id: z.string().max(40).optional(),
  featured: z.boolean().optional(),
  report: z.object({ frame_line: slotText.optional() }).strict().optional(),
  // Post-Wave-2 amendment: overlays may override the family's sharper map
  // wholesale (WP5's loader law — whole-map, like frame_line).
  sharper_questions: z.record(slotText).optional(),
}).strict();

export function validatePackObject(
  obj: unknown,
  tax: Taxonomy
): { errors: string[] } {
  const errors: string[] = [];
  const kind = (obj as { kind?: string })?.kind;
  if (kind === "family") {
    const r = familyPackSchema.safeParse(obj);
    if (!r.success) return { errors: r.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`) };
    const legal = new Set((tax.families[r.data.id]?.extra ?? []).map((e) => e.id));
    for (const id of r.data.taxonomy_extra)
      if (!legal.has(id)) errors.push(`taxonomy_extra "${id}" not in taxonomy.json for ${r.data.id}`);
    for (const q of r.data.baseline_questions)
      for (const v of copyViolations(q.text)) errors.push(`${q.id}: ${v}`);
    for (const v of copyViolations(r.data.prompt)) errors.push(`prompt: ${v}`);
    // WP1b amendment: every user-facing family string is lint-covered, not
    // just the questions (labels, subtitles, and frame lines render too).
    for (const [field, text] of [
      ["label", r.data.label],
      ["picker_subtitle_pattern", r.data.picker_subtitle_pattern],
      ["report.frame_line", r.data.report?.frame_line],
    ] as const)
      for (const v of copyViolations(text ?? "")) errors.push(`${field}: ${v}`);
    const familyScope = familyClusterIds(tax, r.data.id);
    for (const [cid, text] of Object.entries(r.data.sharper_questions ?? {})) {
      if (!familyScope.has(cid) || cid === "unclassified")
        errors.push(`sharper_questions key "${cid}" not a cluster of ${r.data.id}`);
      for (const v of copyViolations(text)) errors.push(`sharper_questions.${cid}: ${v}`);
    }
  } else if (kind === "overlay") {
    const r = overlaySchema.safeParse(obj);
    if (!r.success) return { errors: r.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`) };
    const legal = familyClusterIds(tax, r.data.family);
    for (const id of r.data.taxonomy_extra ?? [])
      if (!legal.has(id))
        errors.push(`overlay taxonomy_extra "${id}" not in taxonomy.json (overlay ids must pre-exist; overlays never mint ids)`);
    for (const s of r.data.baseline_swaps ?? [])
      for (const v of copyViolations(s.question.text)) errors.push(`${s.question.id}: ${v}`);
    if (r.data.prompt) for (const v of copyViolations(r.data.prompt)) errors.push(`prompt: ${v}`);
    for (const [field, text] of [
      ["picker_subtitle", r.data.picker_subtitle],
      ["report.frame_line", r.data.report?.frame_line],
    ] as const)
      for (const v of copyViolations(text ?? "")) errors.push(`${field}: ${v}`);
    const overlayScope = familyClusterIds(tax, r.data.family, r.data.taxonomy_extra ?? []);
    for (const [cid, text] of Object.entries(r.data.sharper_questions ?? {})) {
      if (!overlayScope.has(cid) || cid === "unclassified")
        errors.push(`sharper_questions key "${cid}" not a cluster of ${r.data.family}`);
      for (const v of copyViolations(text)) errors.push(`sharper_questions.${cid}: ${v}`);
    }
  } else {
    errors.push(`unknown pack kind: ${String(kind)}`);
  }
  return { errors };
}

export function validateAllPacks(tax: Taxonomy): string[] {
  const errors: string[] = [];
  for (const sub of ["Families", "Apps"]) {
    const dir = join(PACKS_DIR, sub);
    if (!existsSync(dir)) continue;
    for (const f of readdirSync(dir).filter((f) => f.endsWith(".json")).sort()) {
      const obj = JSON.parse(readFileSync(join(dir, f), "utf8"));
      for (const e of validatePackObject(obj, tax).errors) errors.push(`${sub}/${f}: ${e}`);
    }
  }
  return errors;
}

// ---------------------------------------------------------------------------
// Week instances

const uuidRe = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const uuid = z.string().regex(uuidRe);

const DETECTORS = [
  "spike_day", "quiet_day", "late_night", "cluster_dominates",
  "reasons_collapsing", "cluster_hour_link",
] as const; // D2: no turnback_cluster

export const weekInstanceSchema = z.object({
  schema: z.literal(1),
  study: z.object({
    app_id: z.string().min(1),
    app_name: z.string().min(1),
    pack_id: z.string().regex(/^[a-z][a-z0-9_]*$/),
    family: z.enum(FAMILIES),
    week_index: z.number().int().min(1),
    starts_on: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    ends_on: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  }).strict(),
  baseline: z
    .object({
      answers: z.array(
        z.object({
          question_id: z.string().regex(/^[a-z][a-z0-9_]*$/),
          text: z.string().min(1).max(2000),
          input_method: z.enum(["typed", "spoken", "mixed"]).optional(),
        }).strict()
      ).max(3),
    }).strict()
    .optional(),
  reaches: z.array(
    z.object({
      id: uuid,
      at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
      intercepted: z.boolean(),
      reflection: z.string().min(1).max(4000).optional(),
      input_method: z.enum(["typed", "spoken", "buttons", "mixed"]).optional(),
    }).strict()
  ),
  clusters: z.object({ assignments: z.record(z.string()) }).strict().optional(),
  piles: z.array(
    z.object({
      id: z.string().regex(/^[a-z0-9][a-z0-9_-]*$/),
      parent_cluster_id: z.string(),
      name: z.string().min(1).max(48),
      reflection_ids: z.array(uuid).min(2),
    }).strict()
  ).max(24).optional(),
  quotes: z
    .object({
      top: z.array(uuid).max(3).optional(),
      per_cluster: z.record(z.array(uuid).max(2)).optional(),
    }).strict()
    .optional(),
  sort: z.object({ outcomes: z.record(z.enum(["more", "less", "same"])) }).strict().optional(),
  closing: z
    .object({
      anomaly_answers: z.array(
        z.object({
          detector_id: z.enum(DETECTORS),
          text: z.string().min(1).max(2000),
        }).strict()
      ).max(3).optional(),
      intention: z.object({
        text: z.string().min(1).max(500),
        door_id: z.enum([
          "sharper_question", "window_handoff",
          "skip_mirror_protection", "no_change_keep_watching",
        ]).optional(),
      }).strict().optional(),
      share_card_quote_id: uuid.optional(),
    }).strict()
    .optional(),
}).strict();

export type WeekInstance = z.infer<typeof weekInstanceSchema>;

/** The cross-checks: everything the flat schema cannot say. */
export function validateWeekInstance(obj: unknown, tax: Taxonomy): string[] {
  const r = weekInstanceSchema.safeParse(obj);
  if (!r.success) return r.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`);
  const w = r.data;
  const errors: string[] = [];
  const byId = new Map(w.reaches.map((x) => [x.id, x]));
  const legal = familyClusterIds(tax, w.study.family);
  legal.add("unclassified");

  const assignments = w.clusters?.assignments ?? {};
  for (const [rid, cid] of Object.entries(assignments)) {
    if (!byId.has(rid)) errors.push(`assignment for unknown reach ${rid}`);
    else if (!byId.get(rid)!.reflection) errors.push(`assignment on reflection-less reach ${rid}`);
    if (!legal.has(cid)) errors.push(`unknown cluster id "${cid}" for family ${w.study.family}`);
  }

  for (const p of w.piles ?? []) {
    if (!legal.has(p.parent_cluster_id) || p.parent_cluster_id === "unclassified")
      errors.push(`pile ${p.id}: bad parent cluster "${p.parent_cluster_id}"`);
    let verbatim = false;
    for (const rid of p.reflection_ids) {
      const reach = byId.get(rid);
      if (!reach) { errors.push(`pile ${p.id}: unknown reach ${rid}`); continue; }
      if (assignments[rid] !== p.parent_cluster_id)
        errors.push(`pile ${p.id}: member ${rid} not assigned to ${p.parent_cluster_id}`);
      if (reach.reflection?.toLowerCase().includes(p.name.toLowerCase())) verbatim = true;
    }
    if (!verbatim)
      errors.push(`pile ${p.id}: name "${p.name}" is not a verbatim fragment of any member (0081 rule)`);
  }

  const quoteIds = [
    ...(w.quotes?.top ?? []),
    ...Object.values(w.quotes?.per_cluster ?? {}).flat(),
  ];
  for (const qid of quoteIds) {
    const reach = byId.get(qid);
    if (!reach) errors.push(`quote pick for unknown reach ${qid}`);
    else if (!reach.reflection) errors.push(`quote pick on reflection-less reach ${qid}`);
    else if (reach.input_method === "buttons")
      errors.push(`quote pick ${qid} is buttons-method (0071: ineligible for verbatim quoting)`);
  }

  const pileIds = new Set((w.piles ?? []).map((p) => p.id));
  for (const key of Object.keys(w.sort?.outcomes ?? {})) {
    if (!pileIds.has(key) && !(legal.has(key) && key !== "unclassified"))
      errors.push(`sort outcome for unknown pile/cluster "${key}"`);
  }

  const shareQuote = w.closing?.share_card_quote_id;
  if (shareQuote && !(w.quotes?.top ?? []).includes(shareQuote))
    errors.push(`share_card_quote_id must be one of quotes.top (gate D3: the user picks from their top quotes)`);

  return errors;
}

export function validateAllFixtures(tax: Taxonomy): string[] {
  const dir = join(PACKS_DIR, "Fixtures");
  const errors: string[] = [];
  // *.golden.json are RENDERED REPORTS (WP3's outputs), not week instances —
  // they get their own structural check below.
  const files = readdirSync(dir)
    .filter((f) => f.endsWith(".json") && !f.endsWith(".golden.json"))
    .sort();
  for (const f of files) {
    const obj = JSON.parse(readFileSync(join(dir, f), "utf8"));
    for (const e of validateWeekInstance(obj, tax)) errors.push(`${f}: ${e}`);
  }
  return errors;
}

/** Structural check on the committed report goldens: canonical section keys
 * in canonical order, every block's template id exists in templates.json,
 * no unfilled slot survived into text. Byte-level truth lives in the Swift
 * golden tests; this is the cross-language floor. */
export function validateAllReportGoldens(): string[] {
  const dir = join(PACKS_DIR, "Fixtures");
  const { ids: templateIds } = validateTemplates();
  const errors: string[] = [];
  const files = readdirSync(dir).filter((f) => f.endsWith(".golden.json")).sort();
  for (const f of files) {
    const obj = JSON.parse(readFileSync(join(dir, f), "utf8")) as {
      sections?: { key?: string; blocks?: { template_id?: string; text?: string }[] }[];
    };
    const keys = (obj.sections ?? []).map((s) => s.key);
    if (keys.join(",") !== SECTION_ORDER.join(","))
      errors.push(`${f}: sections are not the canonical 15 in order`);
    for (const s of obj.sections ?? [])
      for (const b of s.blocks ?? []) {
        if (b.template_id && !templateIds.has(b.template_id))
          errors.push(`${f}: unknown template_id ${b.template_id}`);
        if (b.text?.includes("{"))
          errors.push(`${f}: unfilled slot leaked into "${b.text}"`);
      }
  }
  return errors;
}

// ---------------------------------------------------------------------------
// Report skeleton (the canonical order WP3's renderer must emit)

export const SECTION_ORDER = [
  "header", "sort_summary", "counts", "rhythm", "reasons", "quotes",
  "answers_echo", "anomalies", "doors", "share_card", "intention",
  "full_record", "footer", "delta", "archive",
] as const; // D2: no turnbacks section — cut, not hidden
