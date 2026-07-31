// Port of DigestDocument.swift (0057).
//
// The model-facing markdown document: a fenced JSON block for the numbers (the
// only quantitative source), a complete reach-log table, and — in deck mode —
// the card manifest and the closed archetype list. Markdown because it measures
// 30 to 40 percent fewer tokens than JSON for the same content and models read
// tables natively (0041).
//
// THIS FILE IS UNDER GOLDEN CONTROL. Every byte it emits is compared against
// lab/goldens/*.md, which AttentionMirrorTests/DocumentGoldenTests.swift writes
// from the Swift original. Do not "improve" the formatting here: change
// DigestDocument.swift, re-record with scripts/record-goldens.sh, then follow.

import { ARCHETYPES } from "./composer.js";
import { numbersOnly } from "./digest.js";

/** A 4,000-reach week would otherwise render a 40K-token log. */
export const MAX_LOG_ROWS = 250;

export function renderDocument(digest, manifest = null) {
  let doc = `# Week ending ${digest.weekEnding}\n\n`;
  doc += "## Numbers (the only source for counts)\n```json\n";
  doc += canonicalJSON(numbersOnly(digest));
  doc += "\n```\n";

  const log = digest.reachLog ?? [];
  if (log.length > 0) {
    doc += "\n## Reach log\n";
    doc += "| day | time | app | words |\n|---|---|---|---|\n";
    doc += log.slice(0, MAX_LOG_ROWS).map((row) => `| ${row} |`).join("\n");
    if (log.length > MAX_LOG_ROWS) {
      doc += `\n\n...and ${log.length - MAX_LOG_ROWS} more reaches not shown.`;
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
 * One manifest row, with the facts the card is about. The numbers repeat what
 * the digest already vouches for; nothing new enters here.
 */
function cardLine(entry) {
  switch (entry.kind) {
    case "essay":     return "essay: the whole week on one screen";
    case "topApp":    return `topApp: ${entry.app ?? "?"}`;
    case "clock":     return `clock: peak hour ${entry.peakHour ?? 0}`;
    case "ownWords":  return "ownWords: their best verbatim line";
    case "archetype": return "archetype: the label for the week";
    default:          return String(entry.kind);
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
 */
export function canonicalJSON(value) {
  if (value === null || value === undefined) return "null";
  if (Array.isArray(value)) return `[${value.map(canonicalJSON).join(",")}]`;
  switch (typeof value) {
    case "string":  return escapeString(value);
    case "number":  return JSON.stringify(value);
    case "boolean": return value ? "true" : "false";
    case "object": {
      const keys = Object.keys(value)
        .filter((k) => value[k] !== undefined && value[k] !== null)
        .sort();
      return `{${keys.map((k) => `${escapeString(k)}:${canonicalJSON(value[k])}`).join(",")}}`;
    }
    default: return "null";
  }
}

function escapeString(s) {
  return JSON.stringify(s).replace(/\//g, "\\/");
}
