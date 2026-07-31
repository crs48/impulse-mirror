// Port of CardComposer.swift (0057, TypeScript in 0058).
//
// Deterministic card selection: a card is a claim, and claims need evidence
// floors. Every gate here is computed from the digest, so the same week always
// deals the same deck and the model never decides what the week was about,
// only how to say it.
//
// Held to lab/goldens/ by tools/conformance.ts — the manifest changes the
// document, so drift here is drift in what the model is asked.

import type { CardManifestEntry, Tuning, WeeklyDigest } from "./types.ts";
import { APP_TUNING } from "./types.ts";
import { allNumerals, loggedAnswers, totalReaches } from "./digest.ts";

/** Maximal digit runs: "34 reaches, up from 17" -> ["34", "17"]. */
export function numerals(text: string | null | undefined): string[] {
  return String(text ?? "").match(/\d+/g) ?? [];
}

/**
 * The busiest hour, if it clearly dominates: at least `clockPeakFloor` reaches
 * and at least twice the median bucket. A flat histogram has no witching hour.
 */
export function dominantHour(
  histogram: number[] | undefined,
  tuning: Tuning = APP_TUNING,
): number | null {
  if (!Array.isArray(histogram) || histogram.length !== 24) return null;
  const peak = Math.max(...histogram);
  if (peak < tuning.clockPeakFloor) return null;
  const median = [...histogram].sort((a, b) => a - b)[12] ?? 0;
  if (peak < 2 * Math.max(1, median)) return null;
  return histogram.indexOf(peak);
}

/**
 * Hero first, closer last, stat cards between — five kinds maximum, and a thin
 * week deals fewer.
 */
export function manifestFor(
  digest: WeeklyDigest,
  tuning: Tuning = APP_TUNING,
): CardManifestEntry[] {
  const entries: CardManifestEntry[] = [{ kind: "essay", numbers: [] }];

  const top = digest.apps[0];
  if (top && top.reaches >= tuning.topAppFloor) {
    entries.push({
      kind: "topApp",
      app: top.app,
      peakHour: top.peakHour ?? null,
      numbers: [top.reaches, ...numerals(top.comparison).map(Number)],
    });
  }

  const peak = dominantHour(digest.hourHistogram, tuning);
  if (peak !== null) {
    entries.push({
      kind: "clock",
      peakHour: peak,
      numbers: [digest.hourHistogram[peak] ?? 0],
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
export function archetypeFor(digest: WeeklyDigest, tuning: Tuning = APP_TUNING) {
  const total = totalReaches(digest);
  const peak = dominantHour(digest.hourHistogram, tuning);
  const top = digest.apps[0];

  if (total < 15) return "The Ghost" as const;
  if (digest.apps.length === 1) return "One App Wonder" as const;
  if (top && top.reaches * 2 >= total) return "One App Wonder" as const;
  if (peak !== null && (peak >= 22 || peak <= 2)) return "Midnight Scroller" as const;
  if (peak !== null && peak >= 5 && peak <= 9) return "Morning Checker" as const;
  if (digest.apps.length >= 5) return "Channel Surfer" as const;
  if (peak !== null) return "Creature of Habit" as const;
  return "The Regular" as const;
}

/** The numerals one card's copy may contain (CardManifestEntry.allowedNumerals). */
export function allowedNumeralsFor(
  entry: CardManifestEntry,
  digest: WeeklyDigest,
  tuning: Tuning = APP_TUNING,
): Set<string> {
  if (entry.kind === "essay" || entry.kind === "ownWords" || entry.kind === "archetype") {
    return allNumerals(digest, tuning);
  }
  const out = new Set(entry.numbers.map(String));
  if (entry.peakHour != null) {
    out.add(String(entry.peakHour));
    const twelve = entry.peakHour % 12;
    out.add(String(twelve === 0 ? 12 : twelve));
  }
  return out;
}
