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

import { exportRows, ReflectionsExportSchema, WeeklyReviewSchema } from "../src/core/schemas.ts";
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
// symptom was "unrecognised" in the UI. Nothing in the suite noticed. These
// pin both spellings and the one row field the importer branches on.

test("a schema 7 export parses, rows under `reaches`", () => {
  const parsed = ReflectionsExportSchema.safeParse({
    schemaVersion: 7,
    exportedAt: "2026-09-15T20:00:00Z",
    reaches: [{
      timestamp: "2026-09-15T19:30:00Z",
      app: "Instagram",
      appKey: "instagram",
      text: null,
      inputMethod: "none",
      wordCount: 0,
      trigger: "reached for app",
      event: "open",
      intercepted: true,
      counted: true,
      id: "E6E1E0C6-0000-0000-0000-000000000001",
    }],
  });
  expect(parsed.success).toBe(true);
  if (!parsed.success) return;
  expect(exportRows(parsed.data)).toHaveLength(1);
  expect(exportRows(parsed.data)[0]?.counted).toBe(true);
});

test("a schema 6 export still parses, rows under `reflections`", () => {
  const parsed = ReflectionsExportSchema.safeParse({
    schemaVersion: 6,
    exportedAt: "2026-08-01T20:00:00Z",
    reflections: [{
      timestamp: "2026-08-01T19:30:00Z",
      app: "Instagram",
      text: "wanted a break",
      inputMethod: "typed",
      wordCount: 3,
      trigger: "reached for app",
      event: "open",
      id: "E6E1E0C6-0000-0000-0000-000000000002",
    }],
  });
  expect(parsed.success).toBe(true);
  if (!parsed.success) return;
  const rows = exportRows(parsed.data);
  expect(rows).toHaveLength(1);
  // Absent, not false: an older file predates the column, and the importer
  // must not read that absence as "this row is not a reach".
  expect(rows[0]?.counted).toBeUndefined();
});

// Schema 8 added `apps` and `days` beside `reaches` (0093). It is additive, so
// the importer needs no change — this pins that, because "no change needed" is
// exactly the claim that rots silently.
test("a schema 8 export still imports, extra blocks and all", () => {
  const parsed = ReflectionsExportSchema.safeParse({
    schemaVersion: 8,
    exportedAt: "2026-10-07T20:00:00Z",
    timeZone: "Europe/Berlin",
    apps: [{ app: "Instagram", appKey: "instagram",
             periods: [{ from: "2026-03-01T09:00:00Z", to: null }] }],
    days: [{ date: "2026-03-01", app: "Instagram", appKey: "instagram",
             reaches: 2, reflections: 1, partial: true }],
    reaches: [{
      timestamp: "2026-03-01T19:30:00Z",
      app: "Instagram",
      appKey: "instagram",
      text: "wanted a break",
      inputMethod: "typed",
      wordCount: 3,
      trigger: "reached for app",
      event: "open",
      intercepted: true,
      counted: true,
      id: "E6E1E0C6-0000-0000-0000-000000000003",
    }],
  });
  expect(parsed.success).toBe(true);
  if (!parsed.success) return;
  expect(exportRows(parsed.data)).toHaveLength(1);
});

test("neither rows key is a parse failure, not an empty import", () => {
  const parsed = ReflectionsExportSchema.safeParse({ schemaVersion: 7 });
  expect(parsed.success).toBe(false);
});
