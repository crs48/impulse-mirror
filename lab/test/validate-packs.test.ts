import { describe, expect, it } from "vitest";
import {
  SECTION_ORDER,
  copyViolations,
  familyClusterIds,
  loadTaxonomy,
  validateAllFixtures,
  validateAllReportGoldens,
  validateAllPacks,
  validatePackObject,
  validateTemplates,
  validateWeekInstance,
} from "../tools/validate-packs";

/// The packs-ci gate (0083 WP0): every committed pack, template, and fixture
/// validates; deliberately broken ones fail. This suite runs on ubuntu — the
/// contract discipline must never depend on the self-hosted Mac (0070).

const tax = loadTaxonomy();

describe("taxonomy", () => {
  it("has the seven families and six core ids", () => {
    expect(Object.keys(tax.families).sort()).toEqual(
      ["dating", "email", "games", "llm", "messaging", "social_feed", "video"]
    );
    expect(tax.core.map((c) => c.id).sort()).toEqual(
      ["alone", "avoid", "blank", "check", "gap", "share"]
    );
  });

  it("labels pass the copy rules", () => {
    for (const c of tax.core) expect(copyViolations(c.label)).toEqual([]);
    for (const f of Object.values(tax.families))
      for (const e of f.extra) expect(copyViolations(e.label)).toEqual([]);
  });
});

describe("templates", () => {
  it("declare their slots exactly and pass the copy rules", () => {
    const { errors } = validateTemplates();
    expect(errors).toEqual([]);
  });

  it("include no turnback templates (gate D2)", () => {
    const { ids } = validateTemplates();
    for (const id of ids) expect(id).not.toContain("turnback");
  });
});

describe("packs", () => {
  it("every committed pack validates", () => {
    expect(validateAllPacks(tax)).toEqual([]);
  });

  it("rejects an overlay minting a taxonomy id", () => {
    const { errors } = validatePackObject(
      {
        kind: "overlay",
        id: "instagram",
        family: "social_feed",
        noun: { app: "Instagram" },
        picker_subtitle: "your Instagram habit",
        taxonomy_extra: ["brand_new_id"],
      },
      tax
    );
    expect(errors.some((e) => e.includes("brand_new_id"))).toBe(true);
  });

  it("rejects a family pack with a banned token in a baseline question", () => {
    const { errors } = validatePackObject(
      {
        kind: "family",
        id: "video",
        label: "Video",
        picker_subtitle_pattern: "one more video",
        prompt: "What sensation or thought brought you to {app} right now?",
        baseline_questions: [
          { id: "a", text: "What do you hope to improve this week?" },
          { id: "b", text: "Fine question two." },
          { id: "c", text: "Fine question three." },
        ],
        taxonomy_extra: ["one_more", "learn"],
      },
      tax
    );
    expect(errors.some((e) => e.includes("banned token"))).toBe(true);
  });
});

describe("fixtures", () => {
  it("both committed fixtures pass schema and cross-checks", () => {
    expect(validateAllFixtures(tax)).toEqual([]);
  });

  it("the committed report goldens pass the structural floor", () => {
    expect(validateAllReportGoldens()).toEqual([]);
  });

  it("rejects an unknown cluster id", () => {
    const w = minimalWeek();
    w.clusters = { assignments: { [w.reaches[0].id]: "not_a_cluster" } };
    const errors = validateWeekInstance(w, tax);
    expect(errors.some((e) => e.includes("not_a_cluster"))).toBe(true);
  });

  it("rejects a pile whose name is not a verbatim fragment", () => {
    const w = minimalWeek();
    w.clusters = {
      assignments: { [w.reaches[0].id]: "gap", [w.reaches[1].id]: "gap" },
    };
    w.piles = [
      {
        id: "invented",
        parent_cluster_id: "gap",
        name: "the invented pile",
        reflection_ids: [w.reaches[0].id, w.reaches[1].id],
      },
    ];
    const errors = validateWeekInstance(w, tax);
    expect(errors.some((e) => e.includes("verbatim"))).toBe(true);
  });

  it("rejects a buttons-method quote pick (0071)", () => {
    const w = minimalWeek();
    w.reaches[0].input_method = "buttons";
    w.quotes = { top: [w.reaches[0].id] };
    const errors = validateWeekInstance(w, tax);
    expect(errors.some((e) => e.includes("buttons-method"))).toBe(true);
  });

  it("rejects a share-card quote outside quotes.top (gate D3)", () => {
    const w = minimalWeek();
    w.quotes = { top: [w.reaches[0].id] };
    w.closing = { share_card_quote_id: w.reaches[1].id };
    const errors = validateWeekInstance(w, tax);
    expect(errors.some((e) => e.includes("quotes.top"))).toBe(true);
  });
});

describe("report skeleton", () => {
  it("is the 15 canonical keys with turnbacks cut (gate D2)", () => {
    expect(SECTION_ORDER).toHaveLength(15);
    expect(SECTION_ORDER).not.toContain("turnbacks");
    expect(SECTION_ORDER[0]).toBe("header");
    expect(SECTION_ORDER[SECTION_ORDER.length - 1]).toBe("archive");
  });

  it("family scope resolves core + extras", () => {
    const ids = familyClusterIds(tax, "llm");
    expect(ids.has("unblock")).toBe(true);
    expect(ids.has("status")).toBe(false); // social_feed extra
    expect(ids.has("gap")).toBe(true);
  });
});

// A syntactically-valid two-reach week for the rejection tests.
function minimalWeek(): any {
  return {
    schema: 1,
    study: {
      app_id: "instagram",
      app_name: "Instagram",
      pack_id: "instagram",
      family: "social_feed",
      week_index: 1,
      starts_on: "2026-08-17",
      ends_on: "2026-08-23",
    },
    reaches: [
      {
        id: "00000000-0000-4000-8a00-000000000001",
        at: "2026-08-17T09:00:00Z",
        intercepted: true,
        reflection: "kettle's on, two minutes to kill",
        input_method: "typed",
      },
      {
        id: "00000000-0000-4000-8a00-000000000002",
        at: "2026-08-17T10:00:00Z",
        intercepted: true,
        reflection: "waiting for the build to finish",
        input_method: "spoken",
      },
    ],
  };
}
