// Pack resolution: family ⊕ overlay → the per-app pack the app would render
// (0078 pipeline, WP1). Browser-safe on purpose — no node imports, no zod —
// because the preview page runs this in the page. Structural validation is
// NOT this module's job: lab/tools/validate-packs.ts is the gate, and packs
// reaching this code are assumed to have passed it. What this module does
// enforce is the merge law itself (overlay prompt wins, swaps apply by id,
// extras union) and slot-or-die: a resolved string still containing `{` is a
// thrown error, never shipped text (0078's `{`-leak rule).

export interface BaselineQuestion {
  id: string;
  text: string;
}

export interface FamilyPack {
  kind: "family";
  id: string;
  label: string;
  picker_subtitle_pattern: string;
  week_is_about?: string;
  prompt: string;
  baseline_questions: BaselineQuestion[];
  taxonomy_extra: string[];
  report?: { frame_line?: string };
  sharper_questions?: Record<string, string>;
}

export interface OverlayPack {
  kind: "overlay";
  id: string;
  family: string;
  noun: { app: string; open?: string; session?: string; feed?: string };
  picker_subtitle: string;
  prompt?: string;
  baseline_swaps?: { replaces: string; question: BaselineQuestion }[];
  taxonomy_extra?: string[];
  icon_id?: string;
  featured?: boolean;
  report?: { frame_line?: string };
  sharper_questions?: Record<string, string>;
}

export interface Noun {
  app: string;
  open: string;
  session: string;
  feed: string;
}

export interface ResolvedPack {
  /** The overlay id, or `<family>_default` for the no-overlay path. */
  packId: string;
  familyId: string;
  label: string;
  noun: Noun;
  pickerSubtitle: string;
  prompt: string;
  baselineQuestions: BaselineQuestion[];
  /** Family extras first, then overlay additions; deduplicated. */
  taxonomyExtra: string[];
  frameLine?: string;
  /** Whole-map overlay-over-family, like frameLine (WP5's loader law);
   * entries whose text fails slot fill are dropped, not fatal. */
  sharperQuestions?: Record<string, string>;
  featured: boolean;
  source: "overlay" | "family_default";
}

/** Per-entry slot fill with drop-on-failure — a bad sharper entry loses its
 * door rather than sinking the pack (mirrors StudyPacks.swift). */
function fillSharper(
  map: Record<string, string> | undefined,
  noun: Noun,
): Record<string, string> | undefined {
  if (!map) return undefined;
  const out: Record<string, string> = {};
  for (const [k, v] of Object.entries(map)) {
    try {
      out[k] = fillSlots(v, noun);
    } catch {
      // dropped
    }
  }
  return Object.keys(out).length ? out : undefined;
}

/** Mirror of Packs/taxonomy.json, as the preview reads it off disk. */
export interface TaxonomyFile {
  core: { id: string; label: string }[];
  families: Record<string, { extra: { id: string; label: string }[] }>;
}

const SLOT_RE = /\{([a-z][a-z0-9_]*)\}/g;

/**
 * Fill the noun slots in one string. Any slot left over afterwards is a
 * thrown error: an unfilled slot must kill the sentence, never ship (0078).
 */
export function fillSlots(text: string, noun: Noun): string {
  const out = text.replaceAll(SLOT_RE, (whole, name: string) => {
    const value = noun[name as keyof Noun];
    return typeof value === "string" ? value : whole;
  });
  const leftover = out.match(SLOT_RE);
  if (leftover) {
    throw new Error(`unfilled slot ${leftover[0]} in "${text}"`);
  }
  return out;
}

/** The merge: overlay wins field-by-field, swaps replace in place, extras union. */
export function resolvePack(family: FamilyPack, overlay: OverlayPack): ResolvedPack {
  if (overlay.family !== family.id) {
    throw new Error(
      `overlay "${overlay.id}" declares family "${overlay.family}", got "${family.id}"`,
    );
  }

  const noun: Noun = {
    app: overlay.noun.app,
    open: overlay.noun.open ?? "open",
    session: overlay.noun.session ?? "session",
    feed: overlay.noun.feed ?? "feed",
  };

  // Baseline swaps replace the family question with the matching id, keeping
  // its position — the id names the semantic slot, so a rewording keeps the
  // id and the week instance's answers keep pairing with it.
  const questions = family.baseline_questions.map((q) => ({ ...q }));
  for (const swap of overlay.baseline_swaps ?? []) {
    const at = questions.findIndex((q) => q.id === swap.replaces);
    if (at === -1) {
      throw new Error(
        `overlay "${overlay.id}" swaps unknown baseline question "${swap.replaces}"`,
      );
    }
    questions[at] = { ...swap.question };
  }

  const extras = [...family.taxonomy_extra];
  for (const id of overlay.taxonomy_extra ?? []) {
    if (!extras.includes(id)) extras.push(id);
  }

  const frameLine = overlay.report?.frame_line ?? family.report?.frame_line;

  return {
    packId: overlay.id,
    familyId: family.id,
    label: family.label,
    noun,
    pickerSubtitle: fillSlots(overlay.picker_subtitle, noun),
    prompt: fillSlots(overlay.prompt ?? family.prompt, noun),
    baselineQuestions: questions.map((q) => ({ id: q.id, text: fillSlots(q.text, noun) })),
    taxonomyExtra: extras,
    frameLine: frameLine === undefined ? undefined : fillSlots(frameLine, noun),
    sharperQuestions: fillSharper(
      overlay.sharper_questions ?? family.sharper_questions, noun),
    featured: overlay.featured ?? false,
    source: "overlay",
  };
}

/**
 * The no-overlay path (0078: unknown app → family defaults + noun swaps).
 * The picker subtitle comes from the family's pattern; verbs stay generic.
 */
export function resolveFamilyDefault(family: FamilyPack, appName: string): ResolvedPack {
  const noun: Noun = { app: appName, open: "open", session: "session", feed: "feed" };
  return {
    packId: `${family.id}_default`,
    familyId: family.id,
    label: family.label,
    noun,
    pickerSubtitle: fillSlots(family.picker_subtitle_pattern, noun),
    prompt: fillSlots(family.prompt, noun),
    baselineQuestions: family.baseline_questions.map((q) => ({
      id: q.id,
      text: fillSlots(q.text, noun),
    })),
    taxonomyExtra: [...family.taxonomy_extra],
    frameLine: family.report?.frame_line === undefined
      ? undefined
      : fillSlots(family.report.frame_line, noun),
    sharperQuestions: fillSharper(family.sharper_questions, noun),
    featured: false,
    source: "family_default",
  };
}

export interface ClusterChip {
  id: string;
  label: string;
  /** true for a family/overlay extra, false for one of the core six. */
  extra: boolean;
}

/**
 * The resolved pack's cluster vocabulary as chips: the core six in taxonomy
 * order, then the pack's extras. Labels come from Packs/taxonomy.json — the
 * single source of truth for ids and labels; an extra the taxonomy does not
 * know keeps its id as a visible label rather than crashing the preview
 * (the validator, not this page, is the gate that rejects it).
 */
export function clusterChips(tax: TaxonomyFile, resolved: ResolvedPack): ClusterChip[] {
  const chips: ClusterChip[] = tax.core.map((c) => ({ id: c.id, label: c.label, extra: false }));
  const coreIds = new Set(tax.core.map((c) => c.id));
  const labels = new Map(
    (tax.families[resolved.familyId]?.extra ?? []).map((e) => [e.id, e.label]),
  );
  for (const id of resolved.taxonomyExtra) {
    if (coreIds.has(id)) continue;
    chips.push({ id, label: labels.get(id) ?? id, extra: true });
  }
  return chips;
}
