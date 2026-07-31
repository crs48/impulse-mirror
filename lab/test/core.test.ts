// The behaviours the goldens do NOT cover (0058).
//
// lab/goldens/ pins the document and the request body against Swift. It says
// nothing about what happens when a provider 404s, when a model returns half a
// deck, or whether the same seed still means the same week. Those are the
// parts of the port that can rot quietly, so they get tests of their own.

import { describe, expect, test } from "vitest";

import { ladder, PROVIDER_POLICY, requestBody, reviewSchema } from "../src/core/request.ts";
import { decodeReview, describe as describeError, OpenRouterError } from "../src/core/openrouter.ts";
import { buildDeck, checkDeck, lintBadges, missingSlots, passed } from "../src/core/lint.ts";
import { archetypeFor, dominantHour, manifestFor } from "../src/core/composer.ts";
import {
  digestFromRows, meetsEvidenceFloor, parseLogRow, renderLogRow, rowsFromDigest,
} from "../src/core/digest.ts";
import { generateDataset, generateRows, rng } from "../src/core/generate.ts";
import { APP_TUNING, isExperiment } from "../src/core/types.ts";
import { diffCells } from "../src/run/baseline.ts";
import type { Cell, Tuning, WeeklyDigest, WeeklyReview } from "../src/core/types.ts";

const digest: WeeklyDigest = {
  weekEnding: "2026-07-19",
  firstWeek: false,
  lastHeadline: null,
  apps: [
    { app: "Instagram", reaches: 26, comparison: "26 reaches, up from 22 last week", peakHour: 22 },
    { app: "Reddit", reaches: 8, comparison: "8 reaches, same as last week", peakHour: 13 },
  ],
  hourHistogram: [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 3, 1, 1, 1, 0, 0, 0, 2, 4, 12, 3],
  reachLog: [
    "Mon | 10:12pm | Instagram | just for a second",
    "Tue | 1:14pm | Reddit | no reason given",
  ],
};

const fullReview: WeeklyReview = {
  headline: "A week of quick reaches.",
  changed: ["Instagram: more than last week."],
  steady: ["Reddit: about the same."],
  noticing: "You keep saying it will be quick.",
  cards: manifestFor(digest).map((entry) => ({
    kind: entry.kind,
    title: "A title",
    caption: "A caption that stays well inside its cap.",
  })),
  archetype: "Midnight Scroller",
};

describe("the relaxation ladder", () => {
  const body = requestBody({
    model: "a/b", system: "s", document: "d", deck: true,
    temperature: 0.6, allowReasoning: true,
  });

  test("walks reasoning down, then drops require_parameters only", () => {
    const rungs = ladder(body);
    expect(rungs).toHaveLength(4);
    expect(rungs[0]!.reasoning).toEqual({ effort: "medium" });
    expect(rungs[1]!.reasoning).toEqual({ enabled: false });
    expect(rungs[2]!).not.toHaveProperty("reasoning");
    expect(rungs[3]!.provider).not.toHaveProperty("require_parameters");
  });

  test("EVERY rung keeps zdr and data_collection", () => {
    for (const rung of ladder(body)) {
      const provider = rung.provider as Record<string, unknown>;
      expect(provider.zdr, "the privacy pair is not negotiable (0053)").toBe(true);
      expect(provider.data_collection).toBe("deny");
    }
  });

  test("a reasoning-off body has one rung fewer", () => {
    const off = requestBody({
      model: "a/b", system: "s", document: "d", deck: true,
      temperature: 0.6, allowReasoning: false,
    });
    expect(ladder(off)).toHaveLength(3);
  });

  test("the policy object cannot be mutated by a caller", () => {
    expect(Object.isFrozen(PROVIDER_POLICY)).toBe(true);
  });
});

describe("the schema", () => {
  test("deck mode adds card slots and the closed archetype list", () => {
    const deck = reviewSchema(true) as Record<string, any>;
    const plain = reviewSchema(false) as Record<string, any>;
    expect(deck.json_schema.schema.required).toContain("cards");
    expect(plain.json_schema.schema.required).not.toContain("cards");
    expect(deck.json_schema.schema.properties.archetype.enum).toContain("The Ghost");
  });

  test("never carries maxItems, which Anthropic's dialect rejects", () => {
    expect(JSON.stringify(reviewSchema(true))).not.toContain("maxItems");
  });
});

describe("errors", () => {
  const upstream = (status: number) =>
    new OpenRouterError({ kind: "upstream", status, detail: "x" });

  test("400 and 404 relax; 401/402/403 stop the run", () => {
    expect(upstream(404).isRoutingFailure).toBe(true);
    expect(upstream(400).isRoutingFailure).toBe(true);
    expect(upstream(402).isFatal).toBe(true);
    expect(upstream(401).isFatal).toBe(true);
    expect(upstream(429).isRateLimited).toBe(true);
    expect(upstream(429).isFatal).toBe(false);
  });

  test("a truncated response relaxes rather than failing outright", () => {
    expect(new OpenRouterError({ kind: "truncated" }).isRoutingFailure).toBe(true);
  });

  test("every error kind has a human sentence", () => {
    expect(describeError({ kind: "budget" })).toMatch(/budget/);
    expect(describeError({ kind: "aborted" })).toMatch(/stopped/);
  });
});

describe("decodeReview", () => {
  const json = (v: unknown) => JSON.stringify(v);

  test("tolerates a code fence", () => {
    const review = decodeReview("```json\n" + json({
      headline: "h", changed: [], steady: [], noticing: "n",
    }) + "\n```");
    expect(review?.headline).toBe("h");
  });

  test("caps changed and steady at three", () => {
    const review = decodeReview(json({
      headline: "h", noticing: "n",
      changed: ["a", "b", "c", "d"], steady: ["a", "b", "c", "d"],
    }));
    expect(review?.changed).toHaveLength(3);
    expect(review?.steady).toHaveLength(3);
  });

  test("drops a card of an unknown kind instead of failing the decode", () => {
    const review = decodeReview(json({
      headline: "h", changed: [], steady: [], noticing: "n",
      cards: [{ kind: "essay", title: "t", caption: "c" },
              { kind: "invented", title: "t", caption: "c" }],
    }));
    expect(review?.cards).toHaveLength(1);
  });

  test("keeps the first of a duplicated kind", () => {
    const review = decodeReview(json({
      headline: "h", changed: [], steady: [], noticing: "n",
      cards: [{ kind: "essay", title: "first", caption: "c" },
              { kind: "essay", title: "second", caption: "c" }],
    }));
    expect(review?.cards?.[0]?.title).toBe("first");
  });

  test("returns null on garbage rather than throwing", () => {
    expect(decodeReview("{not json")).toBeNull();
    expect(decodeReview(json({ nope: true }))).toBeNull();
  });
});

describe("the deck, and what production would do with it", () => {
  const manifest = manifestFor(digest);

  test("a complete deck builds", () => {
    expect(buildDeck(digest, fullReview, manifest, "The Regular")).not.toBeNull();
  });

  test("a missing slot is a FAILED week, not a patched one (0056)", () => {
    const partial: WeeklyReview = {
      ...fullReview,
      cards: fullReview.cards!.filter((c) => c.kind !== "ownWords"),
    };
    expect(buildDeck(digest, partial, manifest, "The Regular")).toBeNull();
    expect(missingSlots(partial, manifest)).toEqual(["ownWords"]);
  });

  test("an empty caption counts as missing", () => {
    const blank: WeeklyReview = {
      ...fullReview,
      cards: fullReview.cards!.map((c) =>
        c.kind === "clock" ? { ...c, caption: "" } : c),
    };
    expect(buildDeck(digest, blank, manifest, "The Regular")).toBeNull();
  });

  test("an archetype outside the closed list falls back to the computed one", () => {
    const odd = { ...fullReview, archetype: "Invented" as never };
    expect(buildDeck(digest, odd, manifest, "The Regular")?.archetype).toBe("The Regular");
  });
});

describe("the lint", () => {
  test("a clean deck passes", () => {
    expect(passed(checkDeck(fullReview, digest, manifestFor(digest)))).toBe(true);
  });

  test("a number that is nowhere in the week is stray", () => {
    const strayed: WeeklyReview = { ...fullReview, noticing: "You reached 9137 times." };
    const verdict = checkDeck(strayed, digest, manifestFor(digest));
    expect(verdict.strayNumbers).toContain("9137");
    expect(lintBadges(verdict).join(" ")).toContain("9137");
  });

  test("a number the digest vouches for is not", () => {
    const grounded: WeeklyReview = { ...fullReview, noticing: "26 reaches on Instagram." };
    expect(checkDeck(grounded, digest, manifestFor(digest)).strayNumbers).toEqual([]);
  });

  test("catches em dashes, coach phrases and shame words", () => {
    const bad: WeeklyReview = {
      ...fullReview,
      headline: "You should try to improve — you were lazy.",
    };
    const verdict = checkDeck(bad, digest, manifestFor(digest));
    expect(verdict.emDash).toBe(true);
    expect(verdict.bannedPhrase).toBeTruthy();
    expect(verdict.shameWord).toBe("lazy");
    expect(passed(verdict)).toBe(false);
  });

  test("the essay slot gets a longer cap than the others", () => {
    const long = "word ".repeat(60).trim();
    const review: WeeklyReview = {
      ...fullReview,
      cards: fullReview.cards!.map((c) => ({ ...c, caption: long })),
    };
    const verdict = checkDeck(review, digest, manifestFor(digest));
    expect(verdict.overLongSlots).toContain("topApp");
    expect(verdict.overLongSlots).not.toContain("essay");
  });
});

describe("the composer's gates", () => {
  test("a flat histogram has no witching hour", () => {
    expect(dominantHour(Array<number>(24).fill(3))).toBeNull();
  });

  test("a peak must clear both the floor and twice the median", () => {
    const histogram = Array<number>(24).fill(0);
    histogram[22] = 2;
    expect(dominantHour(histogram), "below clockPeakFloor").toBeNull();
    histogram[22] = 3;
    expect(dominantHour(histogram)).toBe(22);
  });

  test("a two-reach app earns no topApp card", () => {
    const thin: WeeklyDigest = { ...digest, apps: [{ app: "X", reaches: 2 }] };
    expect(manifestFor(thin).map((e) => e.kind)).not.toContain("topApp");
  });

  test("the archetype rules run in order", () => {
    expect(archetypeFor({ ...digest, apps: [{ app: "X", reaches: 3 }] })).toBe("The Ghost");
    expect(archetypeFor(digest)).toBe("One App Wonder");
  });
});

describe("experiment mode", () => {
  test("the app's own tuning is not an experiment", () => {
    expect(isExperiment(APP_TUNING)).toBe(false);
  });

  test("any changed constant marks the run", () => {
    const tuned: Tuning = { ...APP_TUNING, topAppFloor: 2 };
    expect(isExperiment(tuned)).toBe(true);
  });

  test("a lowered floor changes the deck the week is dealt", () => {
    const thin: WeeklyDigest = { ...digest, apps: [{ app: "X", reaches: 3 }] };
    const tuned: Tuning = { ...APP_TUNING, topAppFloor: 2 };
    expect(manifestFor(thin, tuned).map((e) => e.kind)).toContain("topApp");
    expect(manifestFor(thin).map((e) => e.kind)).not.toContain("topApp");
  });

  test("the evidence floor is tunable too", () => {
    const thin: WeeklyDigest = { ...digest, apps: [{ app: "X", reaches: 6 }] };
    expect(meetsEvidenceFloor(thin)).toBe(false);
    expect(meetsEvidenceFloor(thin, { ...APP_TUNING, evidenceFloor: 5 })).toBe(true);
  });
});

describe("reach rows", () => {
  test("a log row round-trips", () => {
    const row = { day: "Mon", hour: 21, minute: 5, app: "Instagram", words: "bored" };
    expect(parseLogRow(renderLogRow(row))).toEqual(row);
  });

  test("an empty answer renders as a skip and reads back as one", () => {
    const row = { day: "Sun", hour: 9, minute: 0, app: "Reddit", words: "" };
    expect(renderLogRow(row)).toContain("no reason given");
    expect(parseLogRow(renderLogRow(row))?.words).toBe("");
  });

  test("the two characters that would break a table row are the only edits", () => {
    const row = {
      day: "Mon", hour: 0, minute: 30, app: "X",
      words: "one | two\nthree",
    };
    expect(renderLogRow(row)).toBe("Mon | 12:30am | X | one / two three");
  });

  test("an unparseable line is null, not a crash", () => {
    expect(parseLogRow("nonsense")).toBeNull();
    expect(parseLogRow("Xyz | 9:00am | A | b")).toBeNull();
  });

  test("derived numbers follow the rows", () => {
    const rows = rowsFromDigest(digest);
    const rebuilt = digestFromRows(rows, {
      weekEnding: "2026-07-19", priorCounts: { Instagram: 0 },
    });
    // One Instagram row this week against none last week: the phrase arrives
    // pre-formatted, because the model must never subtract.
    expect(rebuilt.apps.find((a) => a.app === "Instagram")?.comparison)
      .toBe("1 reaches, up from 0 last week");
    expect(rebuilt.hourHistogram.reduce((a, b) => a + b, 0)).toBe(rows.length);
  });
});

describe("the generator", () => {
  test("the LCG matches scripts/regen-fixtures.py", () => {
    const next = rng(12345);
    expect([next(), next(), next(), next(), next()])
      .toEqual([1406932606, 654583775, 1449466924, 229283573, 1109335178]);
  });

  test("a seed names the same week every time", () => {
    const a = generateRows({ seed: 99, total: 40 });
    const b = generateRows({ seed: 99, total: 40 });
    expect(a).toEqual(b);
    expect(generateRows({ seed: 100, total: 40 })).not.toEqual(a);
  });

  test("the skip rate produces a week that is mostly silence", () => {
    const rows = generateRows({ seed: 7, total: 200, skipRate: 0.8 });
    const answered = rows.filter((r) => r.words !== "").length;
    expect(answered / rows.length).toBeLessThan(0.35);
  });

  test("a planted refrain actually recurs", () => {
    const rows = generateRows({
      seed: 3, total: 200, skipRate: 0,
      refrain: { phrase: "just for a second", everyPercent: 30 },
    });
    const hits = rows.filter((r) => r.words === "just for a second").length;
    expect(hits).toBeGreaterThan(20);
  });

  test("a generated week never contradicts itself", () => {
    const generated = generateDataset({ seed: 424242, total: 46 });
    const built = digestFromRows(generated.rows, {
      weekEnding: generated.weekEnding,
      firstWeek: generated.firstWeek,
      lastHeadline: generated.lastHeadline,
      priorCounts: generated.priorCounts,
    });
    const counted = built.apps.reduce((sum, a) => sum + a.reaches, 0);
    expect(counted).toBe(generated.rows.length);
    expect(built.hourHistogram.reduce((a, b) => a + b, 0)).toBe(generated.rows.length);
    expect(built.reachLog).toHaveLength(generated.rows.length);
  });
});

describe("run baselines", () => {
  const cell = (over: Partial<Cell>): Cell => ({
    id: "c", runId: "r", datasetId: "d", datasetName: "week", modelId: "a/b",
    promptVersion: "v10", temperature: 0.6, round: 1, deckMode: true,
    experiment: false, status: { kind: "queued" }, ...over,
  });
  const usage = {
    promptTokens: 1, completionTokens: 1, reasoningTokens: null,
    costUSD: 0.002, costWasReported: true, latencyMs: 100,
  };
  const deck = { weekEnding: "2026-07-19", manifest: [], copy: [],
    archetype: "The Regular" as const };
  const lint = { emDash: false, bannedPhrase: null, overLong: false,
    strayNumbers: [], overLongSlots: [], shameWord: null };

  test("a deck that used to build and now does not is ranked first", () => {
    const before = [
      cell({ modelId: "a/ok", status: { kind: "complete", deck, lint, usage } }),
      cell({ modelId: "b/was-fine", status: { kind: "complete", deck, lint, usage } }),
    ];
    const after = [
      cell({ modelId: "a/ok", status: { kind: "complete", deck, lint, usage } }),
      cell({ modelId: "b/was-fine",
        status: { kind: "incomplete", missing: ["ownWords"], lint, usage } }),
    ];
    const diffs = diffCells(before, after);
    expect(diffs[0]?.modelId).toBe("b/was-fine");
    expect(diffs[0]?.verdict).toBe("now failing");
  });

  test("a changed card slot is reported per slot", () => {
    const withCopy = (caption: string) => cell({
      review: { headline: "h", changed: [], steady: [], noticing: "n",
        cards: [{ kind: "essay", title: "t", caption }] },
      status: { kind: "complete", deck, lint, usage },
    });
    const diffs = diffCells([withCopy("before")], [withCopy("after")]);
    const slot = diffs[0]?.slots.find((s) => s.kind === "essay");
    expect(slot?.changed).toBe(true);
    expect(slot?.before).toContain("before");
    expect(slot?.after).toContain("after");
  });

  test("identical runs report no change at all", () => {
    const same = [cell({ status: { kind: "complete", deck, lint, usage } })];
    const diffs = diffCells(same, same);
    expect(diffs[0]?.verdict).toBe("unchanged");
    expect(diffs[0]?.slots.every((s) => !s.changed)).toBe(true);
    expect(diffs[0]?.costDeltaUSD).toBe(0);
  });
});
