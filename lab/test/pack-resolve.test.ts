// The merge law, proven on the gold pack (WP1). The resolver must produce
// exactly what 0082's screen 1f designed for Instagram from the family pack
// plus the overlay — overlay prompt wins, swaps apply by id in place, extras
// union — and everything it emits must clear the same copy lint the
// validator enforces on the files.

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

import {
  PACKS_DIR,
  copyViolations,
  familyClusterIds,
  loadTaxonomy,
} from "../tools/validate-packs";
import {
  clusterChips,
  fillSlots,
  resolveFamilyDefault,
  resolvePack,
  type FamilyPack,
  type OverlayPack,
} from "../src/packs/resolve.ts";

function readPack<T>(...parts: string[]): T {
  return JSON.parse(readFileSync(join(PACKS_DIR, ...parts), "utf8")) as T;
}

const family = readPack<FamilyPack>("Families", "social_feed.json");
const overlay = readPack<OverlayPack>("Apps", "instagram.json");
const fixture = readPack<{
  baseline?: { answers: { question_id: string }[] };
}>("Fixtures", "week_instagram_dense.json");

describe("the gold pack resolves to the designed Instagram surface", () => {
  const resolved = resolvePack(family, overlay);

  it("carries the picker subtitle, D1 prompt, and frame line", () => {
    expect(resolved.pickerSubtitle).toBe("your Instagram habit");
    expect(resolved.prompt).toBe(
      "What sensation or thought brought you to Instagram right now?",
    );
    expect(resolved.frameLine).toBe("Your algorithm this week");
    expect(resolved.featured).toBe(true);
    expect(resolved.source).toBe("overlay");
  });

  it("resolves the three baseline questions to 0082 screen 1f", () => {
    expect(resolved.baselineQuestions.map((q) => q.id)).toEqual([
      "close_feeling", "hoping_to_find", "one_change",
    ]);
    expect(resolved.baselineQuestions.map((q) => q.text)).toEqual([
      "When you close Instagram, how do you usually feel?",
      // 1f's em dash becomes a colon: the lint bans em dashes everywhere.
      "What do you go there hoping to find: people, escape, inspiration, something else?",
      "If this week changed one thing about you and Instagram, what would you want it to be?",
    ]);
  });

  it("keeps the swap in the family's slot position, under the same id", () => {
    const swapped = resolved.baselineQuestions[1]!;
    expect(swapped.id).toBe("hoping_to_find");
    expect(swapped.text).not.toBe(fillSlots(family.baseline_questions[1]!.text, resolved.noun));
  });

  it("unions the taxonomy extras (family's, since the overlay adds none)", () => {
    expect(resolved.taxonomyExtra).toEqual(["status", "close_friends", "create"]);
  });

  it("answers every baseline question the dense fixture recorded", () => {
    const ids = new Set(resolved.baselineQuestions.map((q) => q.id));
    for (const answer of fixture.baseline?.answers ?? []) {
      expect(ids.has(answer.question_id), answer.question_id).toBe(true);
    }
  });

  it("emits only copy-clean strings", () => {
    const strings = [
      resolved.label,
      resolved.pickerSubtitle,
      resolved.prompt,
      resolved.frameLine ?? "",
      ...resolved.baselineQuestions.map((q) => q.text),
    ];
    for (const text of strings) expect(copyViolations(text), text).toEqual([]);
  });

  it("stays inside the family's legal cluster ids", () => {
    const legal = familyClusterIds(loadTaxonomy(), resolved.familyId);
    for (const id of resolved.taxonomyExtra) expect(legal.has(id), id).toBe(true);
  });

  it("labels every chip from taxonomy.json, core six first", () => {
    const chips = clusterChips(loadTaxonomy(), resolved);
    expect(chips.map((c) => c.id)).toEqual([
      "gap", "avoid", "share", "alone", "check", "blank",
      "status", "close_friends", "create",
    ]);
    expect(chips.find((c) => c.id === "status")?.label).toBe("Measuring up");
    expect(chips.filter((c) => c.extra).map((c) => c.id)).toEqual([
      "status", "close_friends", "create",
    ]);
  });
});

describe("the merge law itself", () => {
  it("lets an overlay prompt win over the family's", () => {
    const resolved = resolvePack(family, {
      ...overlay,
      prompt: "What pulled you into {app} just now?",
    });
    expect(resolved.prompt).toBe("What pulled you into Instagram just now?");
  });

  it("falls back to the family prompt when the overlay has none", () => {
    expect(overlay.prompt).toBeUndefined();
    expect(resolvePack(family, overlay).prompt).toContain("What sensation or thought");
  });

  it("deduplicates the extras union", () => {
    const resolved = resolvePack(family, { ...overlay, taxonomy_extra: ["create"] });
    expect(resolved.taxonomyExtra).toEqual(["status", "close_friends", "create"]);
  });

  it("appends genuinely new overlay extras after the family's", () => {
    const resolved = resolvePack(family, { ...overlay, taxonomy_extra: ["status", "check"] });
    // "check" is core, not an extra — clusterChips must not duplicate it.
    expect(resolved.taxonomyExtra).toEqual(["status", "close_friends", "create", "check"]);
    const chips = clusterChips(loadTaxonomy(), resolved);
    expect(chips.filter((c) => c.id === "check")).toHaveLength(1);
  });

  it("throws on a swap naming an unknown question id", () => {
    expect(() => resolvePack(family, {
      ...overlay,
      baseline_swaps: [{
        replaces: "not_a_question",
        question: { id: "not_a_question", text: "Fine question." },
      }],
    })).toThrow(/unknown baseline question/);
  });

  it("throws on a family mismatch", () => {
    expect(() => resolvePack(family, { ...overlay, family: "video" })).toThrow(/family/);
  });

  it("throws rather than ship an unfilled slot", () => {
    expect(() => resolvePack(
      { ...family, prompt: "What brought you to {aap} right now?" },
      overlay,
    )).toThrow(/unfilled slot/);
  });
});

describe("the family-default path (unknown app, 0078)", () => {
  const resolved = resolveFamilyDefault(family, "Threads");

  it("fills the picker pattern and questions with the app name", () => {
    expect(resolved.pickerSubtitle).toBe("your Threads habit");
    expect(resolved.prompt).toBe(
      "What sensation or thought brought you to Threads right now?",
    );
    expect(resolved.baselineQuestions[0]?.text).toBe(
      "When you close Threads, how do you usually feel?",
    );
    expect(resolved.source).toBe("family_default");
    expect(resolved.packId).toBe("social_feed_default");
    expect(resolved.featured).toBe(false);
  });
});

describe("sharper_questions resolution (post-Wave-2 amendment)", () => {
  it("resolves the gold family map through the overlay path", () => {
    const resolved = resolvePack(family, overlay);
    expect(resolved.sharperQuestions).toEqual({
      avoid: "avoiding what?",
      blank: "what was your thumb looking for?",
    });
  });

  it("an overlay map replaces the family's wholesale", () => {
    const overridden: OverlayPack = {
      ...overlay,
      sharper_questions: { status: "measuring against whom?" },
    };
    const resolved = resolvePack(family, overridden);
    expect(resolved.sharperQuestions).toEqual({
      status: "measuring against whom?",
    });
  });

  it("the family-default path carries the family map", () => {
    const resolved = resolveFamilyDefault(family, "Threads");
    expect(resolved.sharperQuestions?.avoid).toBe("avoiding what?");
  });
});
