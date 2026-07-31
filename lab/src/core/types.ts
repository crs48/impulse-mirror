// The shapes the bench shares with the app (0058).
//
// Mirrors the Swift originals one for one: WeeklyDigest, WeeklyReview,
// CardManifestEntry, CardCopy, CardDeck. When one of those changes, this file
// changes with it and `lab/goldens/` proves whether the rest followed.
//
// ERASABLE TYPESCRIPT ONLY, here and everywhere under src/core/. No enums, no
// decorators, no parameter properties, no namespaces — `node
// tools/conformance.ts` runs under Node's native type stripping so the
// fidelity check needs no install, and every one of those constructs would
// break it. Closed vocabularies are `const` arrays plus a derived union, which
// is better anyway: the array is what the JSON schema needs at runtime.

/** CardKind.allCases, in the order the schema enum lists them. */
export const CARD_KINDS = ["essay", "topApp", "clock", "ownWords", "archetype"] as const;
export type CardKind = (typeof CARD_KINDS)[number];

/** Archetype.allCases raw values. The model picks one of these, verbatim. */
export const ARCHETYPES = [
  "Midnight Scroller",
  "Morning Checker",
  "Boredom Artist",
  "Creature of Habit",
  "Free Spirit",
  "Repeat Customer",
  "Weekend Warrior",
  "The Ghost",
  "One App Wonder",
  "Channel Surfer",
  "The Regular",
] as const;
export type Archetype = (typeof ARCHETYPES)[number];

export interface AppWeek {
  app: string;
  reaches: number;
  /**
   * Pre-formatted week-over-week phrase. Absent on a first week — and `null`
   * in the checked-in fixtures, because Swift wrote a nil optional there.
   * canonicalJSON drops both, so the two are the same document.
   */
  comparison?: string | null;
  peakHour?: number | null;
}

export interface WeeklyDigest {
  weekEnding: string;
  firstWeek: boolean;
  lastHeadline?: string | null;
  apps: AppWeek[];
  hourHistogram: number[];
  /** "Mon | 9:12pm | Instagram | bored", one row per counted reach. */
  reachLog?: string[];
}

export interface CardManifestEntry {
  kind: CardKind;
  app?: string;
  peakHour?: number | null;
  numbers: number[];
}

export interface CardCopy {
  kind: CardKind;
  title: string;
  caption: string;
}

export interface WeeklyReview {
  headline: string;
  changed: string[];
  steady: string[];
  noticing: string;
  cards?: CardCopy[];
  archetype?: Archetype;
}

export interface CardDeck {
  weekEnding: string;
  manifest: CardManifestEntry[];
  copy: CardCopy[];
  archetype: Archetype;
}

/** One editable reach — the only writable surface in the dataset studio. */
export interface ReachRow {
  day: string;
  hour: number;
  minute: number;
  app: string;
  /** Empty means the reach was a skip, which is most of a real week. */
  words: string;
}

export interface LintVerdict {
  emDash: boolean;
  bannedPhrase: string | null;
  overLong: boolean;
  strayNumbers: string[];
  overLongSlots: string[];
  shameWord: string | null;
}

export interface Usage {
  promptTokens: number;
  completionTokens: number;
  reasoningTokens: number | null;
  costUSD: number;
  /** False means the number came from catalog prices, not from OpenRouter. */
  costWasReported: boolean;
  latencyMs: number;
}

export interface CatalogModel {
  id: string;
  name: string;
  promptPricePerToken: number;
  completionPricePerToken: number;
  contextLength: number | null;
  supportsStructuredOutputs: boolean;
}

/**
 * Why a cell has no review. A union rather than a string, so the compiler
 * insists every branch is handled — the "production would fail" case in
 * particular, which used to be a `deck === null` check in two places.
 */
export type BenchError =
  | { kind: "upstream"; status: number; detail: string; retryAfterMs?: number }
  | { kind: "truncated" }
  | { kind: "malformed"; sample: string }
  | { kind: "network"; detail: string }
  | { kind: "budget" }
  | { kind: "aborted" };

export type CellStatus =
  | { kind: "queued" }
  | { kind: "inflight"; relaxedTo?: number }
  | { kind: "complete"; deck: CardDeck; lint: LintVerdict; usage: Usage }
  /**
   * The model answered, but left a manifested slot empty. CardDeck.build
   * returns nil for this, so the app records a FAILED week (0056) — the bench
   * says so rather than filling the hole from the template.
   */
  | { kind: "incomplete"; missing: CardKind[]; lint: LintVerdict; usage: Usage }
  | { kind: "failed"; error: BenchError };

/** One generation: what was asked, and what came back. */
export interface Cell {
  id: string;
  runId: string;
  datasetId: string;
  datasetName: string;
  modelId: string;
  promptVersion: string;
  temperature: number;
  round: number;
  deckMode: boolean;
  /** True when a composer or lint constant was changed from the app's value. */
  experiment: boolean;
  status: CellStatus;
  review?: WeeklyReview;
  /** Present when the deck failed to build — what the model DID write. */
  partialCopy?: CardCopy[];
  pinned?: boolean;
  kept?: boolean;
}

/** A week the bench can run: reach rows plus the framing fields. */
export interface Dataset {
  id: string;
  name: string;
  kind: "fixture" | "saved";
  rows: ReachRow[];
  weekEnding: string;
  firstWeek: boolean;
  lastHeadline: string | null;
  priorCounts: Record<string, number>;
  savedAt?: number;
  spec?: GeneratorSpec;
}

export interface GeneratorSpec {
  seed: number;
  weekEnding: string;
  apps: { name: string; weight: number }[];
  total: number;
  shape: string;
  weekendSkew: number;
  skipRate: number;
  style: string;
  refrain: { phrase: string; everyPercent: number };
  firstWeek: boolean;
  priorMultiplier: number;
  lastHeadline: string;
}

/**
 * The composer gates and lint caps, editable in experiment mode (0058).
 *
 * `APP_TUNING` is what the Swift constants say. Anything else is a divergence
 * from the shipping algorithm, and every cell produced under it is badged so
 * a comparison can never quietly mix the two.
 */
export interface Tuning {
  topAppFloor: number;
  clockPeakFloor: number;
  maxWords: number;
  titleMaxWords: number;
  captionMaxWords: number;
  essayMaxWords: number;
  evidenceFloor: number;
  maxLogRows: number;
}

/** CardComposer.swift, ReviewLint.swift, WeeklyDigest.swift, DigestDocument.swift. */
export const APP_TUNING: Tuning = {
  topAppFloor: 5,
  clockPeakFloor: 3,
  maxWords: 230,
  titleMaxWords: 8,
  captionMaxWords: 40,
  essayMaxWords: 140,
  evidenceFloor: 10,
  maxLogRows: 250,
};

export function isExperiment(tuning: Tuning): boolean {
  return (Object.keys(APP_TUNING) as (keyof Tuning)[])
    .some((key) => tuning[key] !== APP_TUNING[key]);
}
