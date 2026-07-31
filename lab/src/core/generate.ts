// The procedural week generator (0057, TypeScript in 0058).
//
// The fixtures are recordings of eighteen designed weeks, which is right for
// regression testing and useless for the question the bench exists to answer:
// "what does this prompt do with a week shaped like THIS?" So: describe a week
// in six sliders, get reach rows, and let digest.js derive everything else.
//
// The PRNG is the same LCG as scripts/regen-fixtures.py, so a seed names the
// same week in both places, and a week you like can be described to someone
// else as a number.

import type { Dataset, GeneratorSpec, ReachRow } from "./types.ts";

const DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

/**
 * scripts/regen-fixtures.py's Rng, exactly.
 *
 * `1103515245 * s` overflows JavaScript's safe integer range, so the multiply
 * goes through Math.imul (which is mod 2^32); masking to 31 bits afterwards is
 * equivalent because 2^31 divides 2^32.
 */
export function rng(seed: number): () => number {
  let s = (seed >>> 0) & 0xffffffff;
  return () => {
    s = ((Math.imul(1103515245, s) + 12345) >>> 0) & 0x7fffffff;
    return s;
  };
}

/**
 * Hour-of-day shapes, as 24 relative weights. Named for the archetype each one
 * tends to produce, which is how you steer a generated week at the card the
 * composer will deal.
 */
export const HOUR_SHAPES: Record<string, number[]> = {
  "night owl":       [2,1,0,0,0,0,0,1,2,2,1,1,2,2,1,1,2,2,3,4,6,9,9,6],
  "morning checker": [0,0,0,0,0,2,6,9,7,4,3,2,2,2,1,1,1,1,2,2,2,1,0,0],
  "commuter":        [0,0,0,0,0,1,3,7,8,3,2,2,3,2,2,3,7,8,4,2,2,2,1,0],
  "evening slump":   [0,0,0,0,0,0,1,2,2,2,2,3,3,3,2,2,3,4,6,8,9,8,5,2],
  "flat":            Array(24).fill(3),
};

/** Answer registers. A real week is mostly skips; these are what the rest says. */
export const ANSWER_STYLES: Record<string, string[]> = {
  terse: [
    "bored", "tired", "habit", "just checking", "waiting", "no idea",
    "killing time", "one thing", "why not", "restless", "avoiding work",
  ],
  mixed: [
    "just checking one thing before bed",
    "waiting for the kettle",
    "bored at my desk and the meeting is not for ten minutes",
    "wanted to see if she replied",
    "post lunch slump, nothing else to do",
    "put the phone down twice already and here we are",
    "no reason, my thumb got there first",
    "avoiding the thing I said I would do this morning",
    "everyone is asleep and I am wired",
    "quick lap then sleep, allegedly",
    "the day is over and this is the reward apparently",
  ],
  essay: [
    "ok so this is the third time today and I know it, I can narrate it while it happens, which you would think would stop it and it does not. I pick up the phone to check the time and my thumb is already moving. the thing I am avoiding is the same thing I was avoiding on monday and it has not got smaller.",
    "I told myself just for a second. it is never a second. last time it was forty minutes and then the window I had was gone and I felt worse than before because now there was less time to do the thing. and it is not even good, I am not reading anything I care about.",
    "everyone is out tonight and I am not, and I think that is actually what this is. it is not that I want to see anything, I want proof there are other people awake. the feed is the proof. that sounds bleak said out loud but there it is.",
    "the week is about to start and I am trying to get one last thing in before the door closes. one last scroll, just for a second. I know I say that a lot.",
  ],
};

const DEFAULT_APPS = [
  { name: "Instagram", weight: 5 },
  { name: "Reddit", weight: 3 },
  { name: "TikTok", weight: 2 },
];

export const DEFAULT_SPEC: GeneratorSpec = {
  seed: 20260719,
  weekEnding: "2026-07-19",
  apps: DEFAULT_APPS,
  total: 42,
  shape: "night owl",
  weekendSkew: 1.0,     // >1 pushes reaches to Sat/Sun
  skipRate: 0.55,       // fraction of reaches with no reason given
  style: "mixed",
  refrain: { phrase: "just for a second", everyPercent: 14 },
  firstWeek: false,
  priorMultiplier: 0.8, // last week's counts, as a fraction of this week's
  lastHeadline: "A week of quick reaches and one long Tuesday.",
};

/** Weighted pick over an array of non-negative weights. Returns an index. */
function weightedIndex(weights: number[], next: () => number): number {
  const total = weights.reduce((a, b) => a + b, 0);
  if (total <= 0) return next() % weights.length;
  let target = next() % total;
  for (let i = 0; i < weights.length; i++) {
    target -= weights[i] ?? 0;
    if (target < 0) return i;
  }
  return weights.length - 1;
}

/**
 * A week of reach rows. Nothing derived is produced here — no counts, no
 * histogram, no comparisons. Those come from digest.js, which is the only way
 * a generated week can be guaranteed not to contradict itself.
 */
export function generateRows(spec: Partial<GeneratorSpec>): ReachRow[] {
  const s = { ...DEFAULT_SPEC, ...spec };
  const next = rng(s.seed);
  const hours = HOUR_SHAPES[s.shape] ?? HOUR_SHAPES.flat as number[];
  const appWeights = s.apps.map((a) => Math.max(0, a.weight ?? 1));
  const dayWeights = DAYS.map((d) =>
    d === "Sat" || d === "Sun" ? 2 * s.weekendSkew : 2);
  const phrases = ANSWER_STYLES[s.style] ?? ANSWER_STYLES.mixed as string[];

  const rows: ReachRow[] = [];
  for (let i = 0; i < s.total; i++) {
    const hour = weightedIndex(hours, next);
    const day = DAYS[weightedIndex(dayWeights, next)] ?? "Mon";
    const app = s.apps[weightedIndex(appWeights, next)]?.name ?? "an app";
    const minute = next() % 60;

    const skipped = next() % 1000 < s.skipRate * 1000;
    let words = "";
    if (!skipped) {
      const refrain = s.refrain?.phrase && s.refrain.everyPercent > 0
        && next() % 100 < s.refrain.everyPercent;
      words = refrain ? s.refrain.phrase : (phrases[next() % phrases.length] ?? "");
    }
    rows.push({ day, hour, minute, app, words });
  }
  return rows;
}

/**
 * Last week's per-app counts, so this week's comparisons have something to
 * compare to. Derived from the generated rows and the multiplier rather than
 * typed, for the same reason everything else is.
 */
export function priorCountsFor(rows: ReachRow[], multiplier: number): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const r of rows) counts[r.app] = (counts[r.app] ?? 0) + 1;
  const priors: Record<string, number> = {};
  for (const [app, n] of Object.entries(counts)) {
    priors[app] = Math.max(0, Math.round(n * multiplier));
  }
  return priors;
}

/** A generated dataset, ready for the editor: rows plus the framing fields. */
export function generateDataset(spec: Partial<GeneratorSpec>): Omit<Dataset, "id" | "name" | "kind"> & { spec: GeneratorSpec } {
  const s = { ...DEFAULT_SPEC, ...spec };
  const rows = generateRows(s);
  return {
    rows,
    weekEnding: s.weekEnding,
    firstWeek: s.firstWeek,
    lastHeadline: s.firstWeek ? null : s.lastHeadline,
    priorCounts: s.firstWeek ? {} : priorCountsFor(rows, s.priorMultiplier),
    spec: s,
  };
}
