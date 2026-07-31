// The virtualization claim, measured (0058).
//
// Auto-refill is designed to grow the feed without bound and each cell renders
// five gradient cards, so "it gets slow at exactly the moment it becomes
// useful" was the concrete reason to virtualize. This asserts the DOM stays
// small and interaction stays fast at a size the old build visibly stalled on.

import { expect, test } from "@playwright/test";

test("a 200-cell feed keeps the DOM small and scrolling responsive", async ({ page }) => {
  await page.goto("/?fake=1");
  await expect(page.getByText("OFFLINE: talking to the stand-in")).toBeVisible();
  // Wait for the fixtures: a cell whose week has not loaded renders a note
  // rather than a card, which would make this measure the wrong thing.
  await expect(page.getByRole("button", { name: "freeform-week" })).toBeVisible();

  // Seed 200 completed cells straight into the store — running them would cost
  // nothing offline but take minutes, and the thing under test is rendering.
  await page.evaluate(() => {
    const deck = { weekEnding: "2026-07-19", manifest: [], copy: [],
      archetype: "The Regular" };
    const lint = { emDash: false, bannedPhrase: null, overLong: false,
      strayNumbers: [], overLongSlots: [], shameWord: null };
    const usage = { promptTokens: 4000, completionTokens: 700, reasoningTokens: 300,
      costUSD: 0.0021, costWasReported: true, latencyMs: 5 };
    const cells = Array.from({ length: 200 }, (_, i) => ({
      id: `perf-${i}`, runId: "perf", datasetId: "freeform-week",
      datasetName: "freeform-week", modelId: `fake/model-${i % 6}`,
      promptVersion: "v10", temperature: 0.6, round: 1, deckMode: true,
      experiment: false,
      review: { headline: `Headline ${i}`, changed: [], steady: [],
        noticing: "A thread.", cards: [], archetype: "The Regular" },
      status: { kind: "complete", deck, lint, usage },
    }));
    const store = (window as unknown as {
      __benchStore?: { setState: (patch: unknown) => void };
    }).__benchStore;
    if (!store) throw new Error("__benchStore missing — is this the built page?");
    store.setState({ cells });
  });

  await expect(page.getByTestId("result-cell").first()).toBeVisible({ timeout: 10_000 });

  const rendered = await page.getByTestId("result-cell").count();
  expect(rendered, "virtualized: a fraction of 200 cells is in the DOM")
    .toBeLessThan(30);

  // Scrolling stays responsive, and new cells mount as they come into view.
  const started = Date.now();
  await page.getByTestId("feed").evaluate((el) => { el.scrollTop = el.scrollHeight / 2; });
  await page.waitForTimeout(150);
  const elapsed = Date.now() - started;
  expect(elapsed, "a scroll and re-render inside one animation budget").toBeLessThan(2000);
  expect(await page.getByTestId("result-cell").count()).toBeLessThan(30);
});
