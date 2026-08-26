import { readFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  TAXONOMY_IDS,
  classifyAnswer,
  pilesAnswer,
  quotesAnswer,
  studyAnswer,
  studyQuestionRequest,
} from "../src/contracts/study.js";

/// The study desk contract (0083 WP0). Two jobs: prove the wire shapes
/// accept the fixture-shaped world and reject the hostile one, and sync-check
/// the id mirror against Packs/taxonomy.json — the single source of truth.

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

describe("taxonomy mirror", () => {
  it("matches Packs/taxonomy.json exactly", () => {
    const tax = JSON.parse(
      readFileSync(join(ROOT, "Packs", "taxonomy.json"), "utf8")
    );
    const fileIds = [
      ...tax.core.map((c: { id: string }) => c.id),
      ...Object.values(tax.families).flatMap((f: any) =>
        f.extra.map((e: { id: string }) => e.id)
      ),
      ...tax.reserved.map((r: { id: string }) => r.id),
    ].sort();
    expect([...TAXONOMY_IDS].sort()).toEqual(fileIds);
  });
});

describe("answers built from the dense fixture", () => {
  const week = JSON.parse(
    readFileSync(
      join(ROOT, "Packs", "Fixtures", "week_instagram_dense.json"),
      "utf8"
    )
  );

  it("classify: the fixture's assignments parse", () => {
    const answer = {
      kind: "classify",
      assignments: Object.entries(week.clusters.assignments).map(
        ([reflection_id, cluster_id]) => ({ reflection_id, cluster_id })
      ),
    };
    expect(classifyAnswer.parse(answer).assignments).toHaveLength(148);
  });

  it("piles: the fixture's piles parse", () => {
    expect(() =>
      pilesAnswer.parse({ kind: "piles", piles: week.piles })
    ).not.toThrow();
  });

  it("quotes: the fixture's picks parse", () => {
    expect(() =>
      quotesAnswer.parse({
        kind: "quotes",
        top: week.quotes.top,
        per_cluster: week.quotes.per_cluster,
      })
    ).not.toThrow();
  });
});

describe("hostile answers", () => {
  const rid = "00000000-0000-4000-8a00-000000000001";

  it("rejects an unknown cluster id", () => {
    expect(
      studyAnswer.safeParse({
        kind: "classify",
        assignments: [{ reflection_id: rid, cluster_id: "brand_new" }],
      }).success
    ).toBe(false);
  });

  it("rejects four top quotes", () => {
    expect(
      studyAnswer.safeParse({
        kind: "quotes",
        top: [rid, rid, rid, rid],
        per_cluster: {},
      }).success
    ).toBe(false);
  });

  it("rejects a pile parented on unclassified", () => {
    expect(
      studyAnswer.safeParse({
        kind: "piles",
        piles: [
          {
            id: "p",
            parent_cluster_id: "unclassified",
            name: "x",
            reflection_ids: [rid, rid],
          },
        ],
      }).success
    ).toBe(false);
  });

  it("rejects answer text where ids belong", () => {
    expect(
      studyAnswer.safeParse({
        kind: "quotes",
        top: ["her trip looks better than my whole year"],
        per_cluster: {},
      }).success
    ).toBe(false);
  });

  it("rejects a request echoing more than three questions", () => {
    const q = {
      kind: "classify",
      reflections: [{ id: rid, text: "kettle's on" }],
    };
    expect(
      studyQuestionRequest.safeParse({
        schema: 1,
        family: "social_feed",
        questions: [q, q, q, q],
      }).success
    ).toBe(false);
  });
});
