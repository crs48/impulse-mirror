// The preview page's pure half, rendered with the real gold pack against the
// real dense fixture — the same pairing the #/packs page shows. The loader
// half (fetching through the bench plugin) is deliberately untested here;
// these pin what a pack reviewer actually reads.

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { PACKS_DIR, loadTaxonomy } from "../tools/validate-packs";
import { resolvePack, type FamilyPack, type OverlayPack } from "../src/packs/resolve.ts";
import { PackPreviewView, type PreviewWeek } from "../src/components/packs/PackPreview.tsx";

function readPack<T>(...parts: string[]): T {
  return JSON.parse(readFileSync(join(PACKS_DIR, ...parts), "utf8")) as T;
}

const family = readPack<FamilyPack>("Families", "social_feed.json");
const overlay = readPack<OverlayPack>("Apps", "instagram.json");
const week = readPack<PreviewWeek>("Fixtures", "week_instagram_dense.json");
const taxonomy = loadTaxonomy();
const resolved = resolvePack(family, overlay);

describe("the pack preview against the dense Instagram week", () => {
  it("shows the picker subtitle, prompt, and frame line", () => {
    render(<PackPreviewView taxonomy={taxonomy} resolved={resolved} week={week} />);
    expect(screen.getByTestId("picker-subtitle")).toHaveTextContent("your Instagram habit");
    expect(screen.getByTestId("pack-prompt")).toHaveTextContent(
      "What sensation or thought brought you to Instagram right now?",
    );
    expect(screen.getByTestId("frame-line")).toHaveTextContent("Your algorithm this week");
  });

  it("pairs each baseline question with the fixture's recorded answer", () => {
    render(<PackPreviewView taxonomy={taxonomy} resolved={resolved} week={week} />);
    const baseline = screen.getByTestId("baseline-questions");
    expect(within(baseline).getAllByRole("listitem")).toHaveLength(3);
    for (const answer of week.baseline?.answers ?? []) {
      expect(within(baseline).getByText(answer.text)).toBeInTheDocument();
    }
    expect(baseline.textContent).toContain(
      "What do you go there hoping to find: people, escape, inspiration, something else?",
    );
  });

  it("draws taxonomy chips with labels and the fixture's cluster counts", () => {
    render(<PackPreviewView taxonomy={taxonomy} resolved={resolved} week={week} />);
    const chips = screen.getByTestId("taxonomy-chips");
    // Core six plus the three social_feed extras, labelled from taxonomy.json.
    expect(chips.textContent).toContain("Filling a gap / a wait");
    expect(chips.textContent).toContain("Measuring up");
    expect(chips.textContent).toContain("Wanting to make something");
    // Counts come from the fixture's assignments, computed here, not hardcoded.
    const gapCount = Object.values(week.clusters?.assignments ?? {})
      .filter((id) => id === "gap").length;
    expect(gapCount).toBeGreaterThan(0);
    expect(chips.textContent).toContain(`gap · ${gapCount}`);
  });

  it("reports the fixture's size honestly", () => {
    render(<PackPreviewView taxonomy={taxonomy} resolved={resolved} week={week} />);
    const stats = screen.getByTestId("fixture-stats");
    const logged = week.reaches.filter((r) => r.reflection).length;
    expect(stats.textContent).toContain(`${week.reaches.length} reaches`);
    expect(stats.textContent).toContain(`${logged} with a reflection`);
  });
});
