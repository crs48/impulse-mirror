// Port of WeeklyDigest.swift + RealWeekDigest.swift (0057).
//
// The digest is what we are willing to send a model: aggregates only, every
// number computed and verified before it gets there, comparisons pre-formatted
// so the model never does arithmetic. Reach rows are the only writable truth in
// the bench; everything in here is DERIVED from them, which is the same rule
// scripts/regen-fixtures.py enforces on the checked-in fixtures.

import { dominantHour, numerals } from "./composer.js";
import { MAX_LOG_ROWS } from "./document.js";

/** A week thinner than this has nothing to say (WeeklyDigest.evidenceFloor). */
export const EVIDENCE_FLOOR = 10;

const DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

export function totalReaches(digest) {
  return (digest.apps ?? []).reduce((sum, a) => sum + a.reaches, 0);
}

export function meetsEvidenceFloor(digest) {
  return totalReaches(digest) >= EVIDENCE_FLOOR;
}

/**
 * The user's answers, in the order they were given — read back out of the log,
 * which is where they live (0055). A reach with no reflection is a skip and
 * contributes nothing.
 */
export function loggedAnswers(digest) {
  return (digest.reachLog ?? [])
    .map((row) => row.split(" | "))
    .filter((cols) => cols.length === 4 && cols[3] !== "no reason given")
    .map((cols) => cols[3]);
}

/**
 * Every numeral a generated review is allowed to contain — the mechanical half
 * of Grounded. Generous on inclusion (12-hour conversions, date parts, quoted
 * totals), strict on everything else.
 */
export function allNumerals(digest) {
  const out = new Set();
  const add = (n) => out.add(String(n));

  for (const a of digest.apps ?? []) {
    add(a.reaches);
    if (a.peakHour != null) {
      add(a.peakHour);
      const twelve = a.peakHour % 12;
      add(twelve === 0 ? 12 : twelve);
    }
    for (const n of numerals(a.comparison)) out.add(n);
  }
  for (const h of digest.hourHistogram ?? []) add(h);

  const peak = dominantHour(digest.hourHistogram);
  if (peak !== null) {
    add(peak);
    const twelve = peak % 12;
    add(twelve === 0 ? 12 : twelve);
  }

  add(totalReaches(digest));
  add((digest.apps ?? []).length);
  for (const n of numerals(digest.weekEnding)) {
    out.add(n);
    add(Number(n));            // "07" also as "7"
  }
  for (const n of numerals(digest.lastHeadline)) out.add(n);

  const log = digest.reachLog ?? [];
  for (const row of log) for (const n of numerals(row)) out.add(n);
  if (digest.reachLog) {
    add(log.length);
    add(Math.max(0, log.length - MAX_LOG_ROWS));   // the "and N more" line
  }
  return out;
}

/**
 * The digest with the qualitative layer stripped — what goes inside the fenced
 * JSON block, so the numbers stay the only numeric source.
 */
export function numbersOnly(digest) {
  const { reachLog, ...rest } = digest;
  return rest;
}

// MARK: - Building a digest from reach rows

/** 22 -> "10pm". The card faces and the template copy speak the same clock. */
export function twelveHourLabel(hour) {
  const twelve = hour % 12;
  return `${twelve === 0 ? 12 : twelve}${hour < 12 ? "am" : "pm"}`;
}

function clockString(hour, minute) {
  const twelve = hour % 12;
  const mm = String(minute).padStart(2, "0");
  return `${twelve === 0 ? 12 : twelve}:${mm}${hour >= 12 ? "pm" : "am"}`;
}

/**
 * "Mon | 9:12pm | Instagram | bored" — day, time, app, the user's words.
 *
 * The words are carried WHOLE and VERBATIM (0055): not clipped, not lowercased.
 * A row is one line of a markdown table, so the two characters that would break
 * it — the column separator and any newline — are the only edits made.
 */
export function renderLogRow(row) {
  const words = (row.words ?? "").trim() === ""
    ? "no reason given"
    : row.words
        .split(" | ").join(" / ")
        .split(/\r?\n/)
        .map((line) => line.trim())
        .filter(Boolean)
        .join(" ");
  return `${row.day} | ${clockString(row.hour, row.minute)} | ${row.app} | ${words}`;
}

/** The inverse, for pasting a log back into the editor. Returns null if unparseable. */
export function parseLogRow(line) {
  const cols = line.split(" | ").map((c) => c.trim());
  if (cols.length !== 4) return null;
  const [day, time, app, words] = cols;
  const m = /^(\d{1,2}):(\d{2})\s*(am|pm)$/i.exec(time);
  if (!DAYS.includes(day) || !m) return null;
  let hour = Number(m[1]) % 12;
  if (m[3].toLowerCase() === "pm") hour += 12;
  return {
    day,
    hour,
    minute: Number(m[2]),
    app,
    words: words === "no reason given" ? "" : words,
  };
}

export function sortRows(rows) {
  return [...rows].sort((a, b) =>
    DAYS.indexOf(a.day) - DAYS.indexOf(b.day) ||
    a.hour - b.hour ||
    a.minute - b.minute ||
    a.app.localeCompare(b.app));
}

/**
 * Rows -> digest. Every field below is computed; none is typed. `priorCounts`
 * is last week's per-app totals, which is the only thing the comparison strings
 * need — the model never subtracts, so the phrase arrives pre-formatted.
 *
 * Tie-breaks are pinned (apps by count then name, peak hour by earliest) where
 * Swift's Dictionary iteration leaves them unspecified: a bench that reshuffled
 * on every render would be unusable, and the fixtures are recordings whose
 * order is already fixed on disk.
 */
export function digestFromRows(rows, {
  weekEnding,
  firstWeek = false,
  lastHeadline = null,
  priorCounts = {},
} = {}) {
  const sorted = sortRows(rows);

  const counts = new Map();
  const hoursByApp = new Map();
  for (const r of sorted) {
    counts.set(r.app, (counts.get(r.app) ?? 0) + 1);
    if (!hoursByApp.has(r.app)) hoursByApp.set(r.app, []);
    hoursByApp.get(r.app).push(r.hour);
  }

  const apps = [...counts.entries()]
    .map(([app, reaches]) => {
      let comparison;
      if (!firstWeek) {
        const before = priorCounts[app] ?? 0;
        comparison = reaches > before
          ? `${reaches} reaches, up from ${before} last week`
          : reaches < before
            ? `${reaches} reaches, down from ${before} last week`
            : `${reaches} reaches, same as last week`;
      }
      const entry = { app, reaches };
      if (comparison !== undefined) entry.comparison = comparison;
      entry.peakHour = modeOf(hoursByApp.get(app));
      return entry;
    })
    .sort((a, b) => b.reaches - a.reaches || a.app.localeCompare(b.app));

  const hourHistogram = Array(24).fill(0);
  for (const r of sorted) hourHistogram[r.hour] += 1;

  const digest = { weekEnding, firstWeek };
  if (lastHeadline) digest.lastHeadline = lastHeadline;
  digest.apps = apps;
  digest.hourHistogram = hourHistogram;
  digest.reachLog = sorted.map(renderLogRow);
  return digest;
}

/** Most common value, earliest-seen winning a tie (Counter.most_common). */
function modeOf(values) {
  const counts = new Map();
  for (const v of values) counts.set(v, (counts.get(v) ?? 0) + 1);
  let best = null, bestN = -1;
  for (const [v, n] of counts) if (n > bestN) { best = v; bestN = n; }
  return best;
}

/** Reach rows read back out of a digest's log — how a fixture becomes editable. */
export function rowsFromDigest(digest) {
  return (digest.reachLog ?? []).map(parseLogRow).filter(Boolean);
}

/** Last week's per-app counts, recovered from the comparison strings. */
export function priorCountsFromDigest(digest) {
  const priors = {};
  for (const a of digest.apps ?? []) {
    const c = a.comparison ?? "";
    const m = /from (\d+) last week/.exec(c);
    if (m) priors[a.app] = Number(m[1]);
    else if (c.includes("same as last week")) priors[a.app] = a.reaches;
  }
  return priors;
}
