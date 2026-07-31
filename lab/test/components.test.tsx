// Component tests (0058).
//
// The 1,777-line imperative shell this replaced had no test at all, and the
// only way to inspect it was a window hook that existed solely in offline mode.
// These cover the three behaviours a UI regression would quietly break:
//
//   * the studio recomputes every derived number from the rows,
//   * an incomplete deck is badged as a production failure rather than patched,
//   * a key on the dev server is refused rather than politely discouraged.

import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, test } from "vitest";

import type { Cell, Dataset, WeeklyDigest } from "../src/core/types.ts";
import { APP_TUNING } from "../src/core/types.ts";
import { digestFromRows, rowsFromDigest } from "../src/core/digest.ts";
import { manifestFor } from "../src/core/composer.ts";
import { checkDeck } from "../src/core/lint.ts";
import { Studio } from "../src/components/studio/Studio.tsx";
import { ResultCell } from "../src/components/feed/ResultCell.tsx";
import { Rail } from "../src/components/rail/Rail.tsx";
import { useBench } from "../src/store/index.ts";

const rows = [
  { day: "Mon", hour: 21, minute: 5, app: "Instagram", words: "just for a second" },
  { day: "Mon", hour: 22, minute: 5, app: "Instagram", words: "" },
  { day: "Tue", hour: 22, minute: 15, app: "Instagram", words: "tired" },
  { day: "Tue", hour: 22, minute: 40, app: "Instagram", words: "" },
  { day: "Wed", hour: 22, minute: 5, app: "Instagram", words: "" },
  { day: "Wed", hour: 13, minute: 5, app: "Reddit", words: "bored" },
  { day: "Thu", hour: 13, minute: 5, app: "Reddit", words: "" },
  { day: "Thu", hour: 22, minute: 5, app: "Instagram", words: "" },
  { day: "Fri", hour: 22, minute: 5, app: "Instagram", words: "" },
  { day: "Sat", hour: 22, minute: 5, app: "Instagram", words: "" },
  { day: "Sun", hour: 22, minute: 5, app: "Instagram", words: "one more" },
];

const dataset: Dataset = {
  id: "test-week",
  name: "test-week",
  kind: "saved",
  rows,
  weekEnding: "2026-07-19",
  firstWeek: false,
  lastHeadline: null,
  priorCounts: { Instagram: 4, Reddit: 2 },
};

beforeEach(() => {
  useBench.setState({ tuning: { ...APP_TUNING }, datasets: {}, cells: [] });
});

describe("the studio derives everything from the rows", () => {
  test("the derived panel agrees with the rows it was given", () => {
    render(<Studio dataset={dataset} open onClose={() => {}} />);
    const derived = screen.getByTestId("derived");
    // 9 Instagram + 2 Reddit = 11 reaches, over the floor of 10.
    expect(within(derived).getByText("11")).toBeInTheDocument();
    expect(derived.textContent).toContain("9 reaches, up from 4 last week");
    expect(derived.textContent).toContain("met (11 ≥ 10)");
  });

  test("editing one reach moves every number that depends on it", async () => {
    const user = userEvent.setup();
    render(<Studio dataset={dataset} open onClose={() => {}} />);
    await user.click(screen.getByRole("tab", { name: "Edit rows" }));

    const appInputs = screen.getAllByLabelText("app");
    expect(appInputs[0]).toBeDefined();
    await user.clear(appInputs[0]!);
    await user.type(appInputs[0]!, "YouTube");

    const derived = screen.getByTestId("derived");
    expect(derived.textContent, "a new app appears in the derived table")
      .toContain("YouTube");
    expect(derived.textContent, "and it is compared against a prior week of none")
      .toContain("1 reaches, up from 0 last week");
  });

  test("removing rows can drop a week below the evidence floor", async () => {
    const user = userEvent.setup();
    render(<Studio dataset={dataset} open onClose={() => {}} />);
    await user.click(screen.getByRole("tab", { name: "Edit rows" }));

    for (let i = 0; i < 3; i++) {
      const remove = screen.getAllByTitle("remove this reach")[0];
      expect(remove).toBeDefined();
      await user.click(remove!);
    }

    expect(screen.getByTestId("derived").textContent)
      .toContain("BELOW (8 < 10) — the app would say nothing");
  });

  test("no control outside the generator is bound to a derived number", () => {
    render(<Studio dataset={dataset} open onClose={() => {}} />);
    // The derived panel is read-only by construction: it renders tables, not
    // inputs. If a number in there ever becomes editable, this fails.
    const derived = screen.getByTestId("derived");
    expect(within(derived).queryAllByRole("textbox")).toHaveLength(0);
    expect(within(derived).queryAllByRole("spinbutton")).toHaveLength(0);
    expect(within(derived).queryAllByRole("combobox")).toHaveLength(0);
  });
});

describe("the feed tells the truth about a failed week", () => {
  const digest: WeeklyDigest = digestFromRows(rowsFromDigest({
    weekEnding: "2026-07-19", firstWeek: false, apps: [], hourHistogram: [],
    reachLog: rows.map((r) =>
      `${r.day} | ${r.hour % 12 || 12}:${String(r.minute).padStart(2, "0")}`
      + `${r.hour >= 12 ? "pm" : "am"} | ${r.app} | ${r.words || "no reason given"}`),
  }), { weekEnding: "2026-07-19", priorCounts: { Instagram: 4, Reddit: 2 } });

  const manifest = manifestFor(digest);

  const baseCell: Cell = {
    id: "c1", runId: "r1", datasetId: "test-week", datasetName: "test-week",
    modelId: "fake/incomplete", promptVersion: "v10", temperature: 0.6,
    round: 1, deckMode: true, experiment: false,
    status: { kind: "queued" },
  };

  const review = {
    headline: "A week.",
    changed: [], steady: [], noticing: "A thread.",
    cards: manifest
      .filter((e) => e.kind !== "ownWords")
      .map((e) => ({ kind: e.kind, title: "t", caption: "c" })),
    archetype: "The Regular" as const,
  };

  test("an incomplete deck is badged as a production failure", () => {
    render(
      <ResultCell
        cell={{
          ...baseCell,
          review,
          partialCopy: review.cards,
          status: {
            kind: "incomplete",
            missing: ["ownWords"],
            lint: checkDeck(review, digest, manifest),
            usage: {
              promptTokens: 1, completionTokens: 1, reasoningTokens: null,
              costUSD: 0.002, costWasReported: true, latencyMs: 5,
            },
          },
        }}
        digest={digest} tuning={APP_TUNING} prompt="" bodyMode="deck"
        onPin={() => {}} onKeep={() => {}} onRerun={() => {}}
      />,
    );
    expect(screen.getByText(/production would fail/)).toBeInTheDocument();
    expect(screen.getByText(/missing ownWords/)).toBeInTheDocument();
  });

  test("a tuned run is badged as not the app's algorithm", () => {
    render(
      <ResultCell
        cell={{ ...baseCell, experiment: true, review,
          status: { kind: "failed", error: { kind: "aborted" } } }}
        digest={digest} tuning={APP_TUNING} prompt="" bodyMode="deck"
        onPin={() => {}} onKeep={() => {}} onRerun={() => {}}
      />,
    );
    expect(screen.getByText(/not the app’s algorithm/)).toBeInTheDocument();
  });

  test("a failed cell names the provider's actual complaint", () => {
    render(
      <ResultCell
        cell={{
          ...baseCell,
          status: {
            kind: "failed",
            error: { kind: "upstream", status: 404, detail: "No endpoints found" },
          },
        }}
        digest={digest} tuning={APP_TUNING} prompt="" bodyMode="deck"
        onPin={() => {}} onKeep={() => {}} onRerun={() => {}}
      />,
    );
    expect(screen.getByText(/No endpoints found/)).toBeInTheDocument();
  });

  test("model text is never parsed as markup", () => {
    const hostile = {
      ...review,
      headline: "<img src=x onerror=alert(1)>",
      cards: review.cards.map((c) => ({ ...c, caption: "<script>alert(1)</script>" })),
    };
    const { container } = render(
      <ResultCell
        cell={{ ...baseCell, review: hostile,
          status: {
            kind: "incomplete", missing: ["ownWords"],
            lint: checkDeck(hostile, digest, manifest),
            usage: { promptTokens: 1, completionTokens: 1, reasoningTokens: null,
              costUSD: 0, costWasReported: false, latencyMs: 1 },
          } }}
        digest={digest} tuning={APP_TUNING} prompt="" bodyMode="prose"
        onPin={() => {}} onKeep={() => {}} onRerun={() => {}}
      />,
    );
    expect(container.querySelector("script")).toBeNull();
    expect(container.querySelector("img")).toBeNull();
    expect(screen.getByText("<img src=x onerror=alert(1)>")).toBeInTheDocument();
  });
});

describe("the dev-server guardrail", () => {
  test("the rule itself: a key is only usable off the dev server", async () => {
    const mode = await import("../src/run/mode.ts");
    // In vitest, import.meta.env.DEV is true and OFFLINE is false, which is
    // exactly the combination the guard exists to refuse.
    expect(mode.IS_DEV_SERVER).toBe(true);
    expect(mode.keyIsUsable(false), "no key, nothing to protect").toBe(true);
    expect(mode.keyIsUsable(true), "a key on the dev server is refused").toBe(false);
  });

  test("the rail refuses rather than merely discouraging", () => {
    useBench.setState({ apiKey: "sk-or-v1-pretend" });
    render(<Rail />);
    expect(screen.getByTestId("dev-server-warning")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Run" })).toBeDisabled();
  });

  test("clearing the key clears the refusal", () => {
    useBench.setState({ apiKey: "" });
    render(<Rail />);
    expect(screen.queryByTestId("dev-server-warning")).toBeNull();
  });
});
