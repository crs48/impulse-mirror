// Port of CardComposer.swift + the CardKind/Archetype vocabularies (0057).
//
// Deterministic card selection: a card is a claim, and claims need evidence
// floors. Every gate here is computed from the digest, so the same week always
// deals the same deck and the model never decides what the week was about,
// only how to say it.
//
// Held to lab/goldens/ by lab/tools/conformance.mjs — the manifest changes the
// document, so drift here is drift in what the model is asked.
//
// digest.js imports dominantHour from here and this imports three readers back
// from it. The cycle is fine: every export on both sides is a hoisted function
// declaration, so neither module reads the other's bindings at evaluation time.
import { totalReaches, loggedAnswers, allNumerals } from "./digest.js";

/** CardKind.allCases, in the order the schema enum lists them. */
export const CARD_KINDS = ["essay", "topApp", "clock", "ownWords", "archetype"];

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
];

/** The hero needs a real subject, not a two-reach cameo. */
export const TOP_APP_FLOOR = 5;
/** A clock card needs an actual peak. */
export const CLOCK_PEAK_FLOOR = 3;

/** Maximal digit runs: "34 reaches, up from 17" -> ["34", "17"]. */
export function numerals(text) {
  return String(text ?? "").match(/\d+/g) ?? [];
}

/**
 * The busiest hour, if it clearly dominates: at least CLOCK_PEAK_FLOOR reaches
 * and at least twice the median bucket. A flat histogram has no witching hour.
 */
export function dominantHour(histogram) {
  if (!Array.isArray(histogram) || histogram.length !== 24) return null;
  const peak = Math.max(...histogram);
  if (peak < CLOCK_PEAK_FLOOR) return null;
  const median = [...histogram].sort((a, b) => a - b)[12];
  if (peak < 2 * Math.max(1, median)) return null;
  return histogram.indexOf(peak);
}

/**
 * Hero first, closer last, stat cards between — five kinds maximum, and a thin
 * week deals fewer.
 */
export function manifestFor(digest) {
  const entries = [{ kind: "essay", numbers: [] }];

  const top = digest.apps?.[0];
  if (top && top.reaches >= TOP_APP_FLOOR) {
    const numbers = [top.reaches, ...numerals(top.comparison).map(Number)];
    entries.push({
      kind: "topApp",
      app: top.app,
      peakHour: top.peakHour ?? null,
      numbers,
    });
  }

  const peak = dominantHour(digest.hourHistogram);
  if (peak !== null) {
    entries.push({
      kind: "clock",
      peakHour: peak,
      numbers: [digest.hourHistogram[peak]],
    });
  }

  if (loggedAnswers(digest).length > 0) {
    entries.push({ kind: "ownWords", numbers: [] });
  }

  entries.push({ kind: "archetype", numbers: [] });
  return entries;
}

/**
 * The deterministic archetype: the template's pick, and the stand-in when a
 * model's choice falls outside the closed list. Rules run in order; the first
 * that fits names the week.
 */
export function archetypeFor(digest) {
  const total = totalReaches(digest);
  const peak = dominantHour(digest.hourHistogram);

  if (total < 15) return "The Ghost";
  if (digest.apps.length === 1) return "One App Wonder";
  if (digest.apps[0] && digest.apps[0].reaches * 2 >= total) return "One App Wonder";
  if (peak !== null && (peak >= 22 || peak <= 2)) return "Midnight Scroller";
  if (peak !== null && peak >= 5 && peak <= 9) return "Morning Checker";
  if (digest.apps.length >= 5) return "Channel Surfer";
  if (peak !== null) return "Creature of Habit";
  return "The Regular";
}

/** The numerals one card's copy may contain (CardManifestEntry.allowedNumerals). */
export function allowedNumeralsFor(entry, digest) {
  if (entry.kind === "essay" || entry.kind === "ownWords" || entry.kind === "archetype") {
    return allNumerals(digest);
  }
  const out = new Set(entry.numbers.map(String));
  if (entry.peakHour != null) {
    out.add(String(entry.peakHour));
    const twelve = entry.peakHour % 12;
    out.add(String(twelve === 0 ? 12 : twelve));
  }
  return out;
}
