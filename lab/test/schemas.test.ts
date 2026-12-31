// The wire schema, pinned to Swift (0058).
//
// lab/goldens/*.md pins what the bench SENDS. This pins what it accepts BACK:
// DocumentGoldenTests writes a decoded WeeklyReview with every field populated,
// and the bench's zod schema has to accept it. A Swift-side change to
// reviewSchema — a renamed field, a new card kind, a new archetype — now fails
// here rather than at runtime in front of someone comparing models.

import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { expect, test } from "vitest";

import { exportRows, ReflectionsExportSchema, rowsFromExport, WeeklyReviewSchema } from "../src/core/schemas.ts";
import { ARCHETYPES, CARD_KINDS } from "../src/core/types.ts";
import { decodeReview } from "../src/core/openrouter.ts";

const GOLDEN = join(dirname(fileURLToPath(import.meta.url)),
  "..", "goldens", "decoded-review.json");

test("the schema accepts what Swift decodes", async () => {
  const golden = await readFile(GOLDEN, "utf8");
  const parsed = WeeklyReviewSchema.safeParse(JSON.parse(golden));
  expect(parsed.success ? null : parsed.error.issues,
    "re-record with scripts/record-goldens.sh, then follow in core/schemas.ts")
    .toBeNull();
});

test("and decodeReview round-trips it whole", async () => {
  const golden = await readFile(GOLDEN, "utf8");
  const review = decodeReview(golden);
  expect(review).not.toBeNull();
  expect(review?.cards?.map((c) => c.kind)).toEqual([...CARD_KINDS]);
  expect(ARCHETYPES).toContain(review?.archetype);
});

test("every card kind Swift knows about is a kind the schema knows", async () => {
  const golden = JSON.parse(await readFile(GOLDEN, "utf8")) as
    { cards: { kind: string }[] };
  // The golden carries one card per CardKind.allCases, so this fails the moment
  // Swift grows a sixth kind and the port has not followed.
  expect(golden.cards.map((c) => c.kind).sort()).toEqual([...CARD_KINDS].sort());
});

// The app's export, pinned to Swift (0093).
//
// The importer reads this file whenever someone pastes their own export into
// the Studio, and it broke silently once already: schema 7 renamed the rows
// from `reflections` to `reaches`, the zod parse started failing, and the only
// symptom was "unrecognised" in the UI. Nothing in the suite noticed. People
// keep old files, so the shapes the app no longer writes are pinned here too.

const rowsOf = (payload: unknown) => exportRows(ReflectionsExportSchema.parse(payload));
const clock = (at: Date) => [at.getUTCMonth() + 1, at.getUTCDate(), at.getUTCHours(), at.getUTCMinutes()];

// Through schema 8 the timestamp was an instant displayed in the lab's zone.
function legacyClock(timestamp: string) {
  const at = new Date(timestamp);
  return new Date(Date.UTC(at.getFullYear(), at.getMonth(), at.getDate(),
                           at.getHours(), at.getMinutes(), at.getSeconds()));
}

// Lines of a file the app wrote from a made-up log (0094), cut down. The two distances
// from UTC cannot both be this machine's, so reading the hours off its own clock would
// fail here.
test("a schema 9 export gives the reaches at the phone's own hours, and no notes", () => {
  const rows = rowsOf({
    aboutThisFile: { whatThisIs: "One person's own record from the app Impulse Mirror." },
    schemaVersion: 9,
    exportedAt: "2026-12-20T18:30:00-08:00",
    timeZone: "America/Los_Angeles",
    totals: { reaches: 2, asked: 1, answered: 1, otherNotes: 1 },
    apps: [], months: [], days: [],
    reaches: [
      { time: "2026-12-20T17:15:36-08:00", app: "X", question: "answered",
        reflection: "wanted to see if anyone replied", reflectionEntry: "spoken",
        recorded: "automatically" },
      { time: "2026-10-04T23:05:00+05:45", app: "Chess (2)", question: "not asked",
        reflection: null, reflectionEntry: null, recorded: "automatically" },
    ],
    otherNotes: [
      { time: "2026-12-20T12:00:00-08:00", app: "X", kind: "journal",
        reflection: "just writing", reflectionEntry: "typed" },
    ],
  });
  expect(rows.map((r) => [r.app, r.words])).toEqual([
    ["X", "wanted to see if anyone replied"],
    ["Chess (2)", ""],
  ]);
  expect(rows.map((r) => clock(r.wallTime))).toEqual([[12, 20, 17, 15], [10, 4, 23, 5]]);
});

test("schema 9 keeps the phone's clock and calendar week across a local DST gap", () => {
  const times = [
    "2026-02-22T23:59:59", // outside both weeks
    "2026-02-23T00:00:00", "2026-03-01T23:59:59", // prior week
    "2026-03-02T00:00:00", "2026-03-08T02:30:00", "2026-03-08T23:59:59",
    "2026-03-09T00:00:00", // following week
  ];
  const payload = ReflectionsExportSchema.parse({
    schemaVersion: 9,
    reaches: times.map((time) => ({ app: "X", time: time + "+00:00", reflection: null })),
  });
  const { rows, priorCounts } = rowsFromExport(payload, "2026-03-08");
  expect(priorCounts).toEqual({ X: 2 });
  expect(rows.map(({ day, hour, minute }) => [day, hour, minute])).toEqual([
    ["Mon", 0, 0], ["Sun", 2, 30], ["Sun", 23, 59],
  ]);
});

test("schemas 7 and 8 give their counted rows, wordless ones included", () => {
  const row = {
    timestamp: "2026-09-15T19:30:00Z", app: "Instagram", appKey: "instagram",
    text: null as string | null, inputMethod: "none", wordCount: 0,
    trigger: "reached for app", event: "open", intercepted: true, counted: true,
    id: "E6E1E0C6-0000-0000-0000-000000000001",
  };
  const reaches = [row, { ...row, text: "stayed too long", inputMethod: "typed",
                          trigger: "after closing", event: "close", counted: false }];
  const expected = [{ wallTime: legacyClock("2026-09-15T19:30:00Z"), app: "Instagram", words: "" }];

  expect(rowsOf({ schemaVersion: 7, exportedAt: "2026-09-15T20:00:00Z", reaches })).toEqual(expected);
  expect(rowsOf({
    schemaVersion: 8, exportedAt: "2026-10-07T20:00:00Z", timeZone: "Europe/Berlin",
    apps: [{ app: "Instagram", appKey: "instagram",
             periods: [{ from: "2026-03-01T09:00:00Z", to: null }] }],
    days: [{ date: "2026-03-01", app: "Instagram", appKey: "instagram",
             reaches: 2, reflections: 1, partial: true }],
    reaches,
  })).toEqual(expected);
});

// Before schema 7 the rows were `reflections` and had no `counted`. Its absence
// is not "this row is not a reach"; what the row says about its trigger is.
test("schemas 5 and 6 still give their reaches", () => {
  const row = {
    timestamp: "2026-08-01T19:30:00Z", app: "Instagram", text: "wanted a break",
    inputMethod: "typed", wordCount: 3, trigger: "reached for app",
    id: "E6E1E0C6-0000-0000-0000-000000000002",
  };
  const reflections = [row, { ...row, text: "just writing", trigger: "self-started" }];
  const expected = [{ wallTime: legacyClock("2026-08-01T19:30:00Z"), app: "Instagram", words: "wanted a break" }];

  expect(rowsOf({ schemaVersion: 5, exportedAt: "2026-07-20T20:00:00Z", reflections })).toEqual(expected);
  expect(rowsOf({ schemaVersion: 6, exportedAt: "2026-08-01T20:00:00Z",
                  reflections: reflections.map((r) => ({ ...r, event: "open" })) })).toEqual(expected);
});

test("neither rows key is a parse failure, not an empty import", () => {
  expect(ReflectionsExportSchema.safeParse({ schemaVersion: 9 }).success).toBe(false);
});
