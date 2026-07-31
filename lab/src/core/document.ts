// Port of DigestDocument.swift (0057, TypeScript in 0058).
//
// The model-facing markdown document: a fenced JSON block for the numbers (the
// only quantitative source), a complete reach-log table, and — in deck mode —
// the card manifest and the closed archetype list.
//
// THIS FILE IS UNDER GOLDEN CONTROL. Every byte it emits is compared against
// lab/goldens/*.md, which AttentionMirrorTests/DocumentGoldenTests.swift writes
// from the Swift original. Do not "improve" the formatting here: change
// DigestDocument.swift, re-record with scripts/record-goldens.sh, then follow.

import type { CardManifestEntry, Tuning, WeeklyDigest } from "./types.ts";
import { APP_TUNING, ARCHETYPES } from "./types.ts";
import { numbersOnly } from "./digest.ts";

export function renderDocument(
  digest: WeeklyDigest,
  manifest: CardManifestEntry[] | null = null,
  tuning: Tuning = APP_TUNING,
): string {
  let doc = `# Week ending ${digest.weekEnding}\n\n`;
  doc += "## Numbers (the only source for counts)\n```json\n";
  doc += canonicalJSON(numbersOnly(digest));
  doc += "\n```\n";

  const log = digest.reachLog ?? [];
  if (log.length > 0) {
    doc += "\n## Reach log\n";
    doc += "| day | time | app | words |\n|---|---|---|---|\n";
    doc += log.slice(0, tuning.maxLogRows).map((row) => `| ${row} |`).join("\n");
    if (log.length > tuning.maxLogRows) {
      doc += `\n\n...and ${log.length - tuning.maxLogRows} more reaches not shown.`;
    }
    doc += "\n";
  }

  if (manifest && manifest.length > 0) {
    doc += "\n## Cards (write copy for exactly these)\n";
    for (const entry of manifest) doc += `- ${cardLine(entry)}\n`;
    doc += "\n## Archetypes (choose one, verbatim)\n";
    for (const archetype of ARCHETYPES) doc += `- ${archetype}\n`;
  }
  return doc;
}

/**
 * What a request for this digest would carry — the document exactly as the
 * client builds it, given the same deck setting. Mirrors
 * `DigestDocument.preview(for:deckMode:)`, which exists because the app's own
 * preview once drifted from its request (0057).
 */
export function previewDocument(
  digest: WeeklyDigest,
  manifest: CardManifestEntry[] | null,
  deckMode: boolean,
  tuning: Tuning = APP_TUNING,
): string {
  return renderDocument(digest, deckMode ? manifest : null, tuning);
}

/**
 * One manifest row, with the facts the card is about. The numbers repeat what
 * the digest already vouches for; nothing new enters here.
 */
function cardLine(entry: CardManifestEntry): string {
  switch (entry.kind) {
    case "essay": return "essay: the whole week on one screen";
    case "topApp": return `topApp: ${entry.app ?? "?"}`;
    case "clock": return `clock: peak hour ${entry.peakHour ?? 0}`;
    case "ownWords": return "ownWords: their best verbatim line";
    case "archetype": return "archetype: the label for the week";
  }
}

/**
 * Foundation's `JSONEncoder(outputFormatting: .sortedKeys)`, reproduced.
 *
 * Three differences from a bare `JSON.stringify` matter, and all three are load
 * bearing because the output is inside a golden:
 *
 * 1. Keys are sorted at every level.
 * 2. Absent optionals are OMITTED, not emitted as null — synthesized Codable
 *    uses `encodeIfPresent`, so a first week has no `comparison` key at all.
 * 3. Forward slashes are escaped (`x\/y`). Foundation does this; JavaScript
 *    does not, and a single app name with a slash in it would otherwise split
 *    the two implementations apart.
 *
 * All three look like bugs. They are the reason 18 goldens pass.
 */
export function canonicalJSON(value: unknown): string {
  if (value === null || value === undefined) return "null";
  if (Array.isArray(value)) return `[${value.map(canonicalJSON).join(",")}]`;
  switch (typeof value) {
    case "string": return escapeString(value);
    case "number": return JSON.stringify(value);
    case "boolean": return value ? "true" : "false";
    case "object": {
      const record = value as Record<string, unknown>;
      const keys = Object.keys(record)
        .filter((k) => record[k] !== undefined && record[k] !== null)
        .sort();
      return `{${keys.map((k) => `${escapeString(k)}:${canonicalJSON(record[k])}`).join(",")}}`;
    }
    default: return "null";
  }
}

function escapeString(s: string): string {
  return JSON.stringify(s).replace(/\//g, "\\/");
}
