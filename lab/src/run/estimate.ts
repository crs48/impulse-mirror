// The pre-run cost estimate (0058).
//
// Deliberately pessimistic on the output side: OpenRouter derives the thinking
// budget from max_tokens, so a medium-effort run bills thousands of tokens that
// never appear in the answer. An estimate that flattered would be worse than
// none, because the budget cap is the thing standing between a slate and a
// surprising bill.

import { meetsEvidenceFloor } from "../core/digest.ts";
import type { BenchState } from "../store/index.ts";
import { activeDatasets, currentPrompt, digestOf } from "../store/index.ts";
import { documentFor } from "./queue.ts";

export interface Estimate {
  cells: number;
  usd: number;
  skippedWeeks: number;
  text: string;
}

const DECK_OUTPUT_TOKENS = 2400;
const PROSE_OUTPUT_TOKENS = 900;
const THINKING_TOKENS = 2000;

export function estimateRound(s: BenchState): Estimate {
  // Weeks below the evidence floor never run, so they must not be estimated
  // either — an estimate that counts a week the bench will refuse to generate
  // is the same lie the template floor used to tell about failed generations.
  const runnable = activeDatasets(s)
    .filter((d) => meetsEvidenceFloor(digestOf(d), s.tuning));
  const skippedWeeks = s.activeIds.length - runnable.length;
  const cells = runnable.length * s.selectedModels.length;

  const outputTokens = (s.deckMode ? DECK_OUTPUT_TOKENS : PROSE_OUTPUT_TOKENS)
    + (s.reasoning ? THINKING_TOKENS : 0);
  const promptChars = currentPrompt(s).length;

  let usd = 0;
  for (const dataset of runnable) {
    const { document } = documentFor(dataset, s.deckMode, s.tuning);
    const inputTokens = (document.length + promptChars) / 4;
    for (const id of s.selectedModels) {
      const model = s.models.find((m) => m.id === id);
      if (!model) continue;
      usd += inputTokens * model.promptPricePerToken
        + outputTokens * model.completionPricePerToken;
    }
  }

  const text = cells === 0
    ? (s.selectedModels.length === 0
      ? "select at least one model"
      : "every selected week is below the evidence floor")
    : `${cells} cell${cells > 1 ? "s" : ""} · about $${usd.toFixed(4)} per round `
      + "(pessimistic)"
      + (skippedWeeks
        ? ` · ${skippedWeeks} week${skippedWeeks > 1 ? "s" : ""} below the floor, skipped`
        : "");

  return { cells, usd, skippedWeeks, text };
}
