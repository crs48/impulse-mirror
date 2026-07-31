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

import { WeeklyReviewSchema } from "../src/core/schemas.ts";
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
