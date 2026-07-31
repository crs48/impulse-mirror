// The run queue (0058). Deliberately NOT a hook.
//
// This is a worker pool with an AbortController, a spend ceiling, and a
// per-cell relaxation ladder. Expressing it as an effect would put its lifetime
// under React's control, which is exactly wrong for something that has to
// survive a re-render and stop on a 402. It reads config through
// `useBench.getState()` and writes results through actions; components
// subscribe and never drive.

import type { Cell, Dataset, Tuning } from "../core/types.ts";
import { isExperiment } from "../core/types.ts";
import { archetypeFor, manifestFor } from "../core/composer.ts";
import { meetsEvidenceFloor } from "../core/digest.ts";
import { renderDocument } from "../core/document.ts";
import { buildDeck, checkDeck, missingSlots } from "../core/lint.ts";
import { generate, OpenRouterError } from "../core/openrouter.ts";
import { activeDatasets, currentPrompt, digestOf, useBench } from "../store/index.ts";
import { recordCell, recordRun } from "./history.ts";
import { API_BASE, OFFLINE } from "./mode.ts";

/** The queue's own runtime state. Never in the store: it is not serialisable. */
let aborter: AbortController | null = null;

export function abortRun(): void {
  aborter?.abort();
  useBench.setState({ autoRefill: false, runStatus: "stopping…" });
}

export function isAborted(): boolean {
  return aborter?.signal.aborted ?? false;
}

/** What the bench will actually send for one dataset — derived, never stored. */
export function documentFor(dataset: Dataset, deckMode: boolean, tuning: Tuning) {
  const digest = digestOf(dataset);
  const manifest = deckMode ? manifestFor(digest, tuning) : null;
  return { digest, manifest, document: renderDocument(digest, manifest, tuning) };
}

/**
 * datasets × models, for one prompt and one temperature. Weeks below the
 * evidence floor are skipped here rather than failed later: the app would say
 * nothing at all for such a week, so the bench does not generate one either.
 */
export function buildCells(round: number, runId: string): Cell[] {
  const s = useBench.getState();
  const experiment = isExperiment(s.tuning);
  const cells: Cell[] = [];

  for (const dataset of activeDatasets(s)) {
    const digest = digestOf(dataset);
    if (!meetsEvidenceFloor(digest, s.tuning)) continue;

    for (const modelId of s.selectedModels) {
      cells.push({
        id: `${runId}-${round}-${cells.length}`,
        runId,
        datasetId: dataset.id,
        datasetName: dataset.name,
        modelId,
        promptVersion: s.promptVersion,
        temperature: s.temperature,
        round,
        deckMode: s.deckMode,
        experiment,
        status: { kind: "queued" },
      });
    }
  }
  return cells;
}

export async function runRound(): Promise<void> {
  const s = useBench.getState();
  if (s.running) return;

  const key = s.apiKey.trim() || (OFFLINE ? "offline" : "");
  if (!key) {
    useBench.setState({
      runStatus: "no key: paste one, or open with ?fake=1 to work offline",
    });
    return;
  }

  const budget = Number(s.budget);
  if (!Number.isFinite(budget) || budget <= 0) {
    useBench.setState({
      runStatus: "set a budget first — the cap is required, because a slate "
        + "that keeps refilling is a slate that keeps spending",
    });
    return;
  }
  if (s.spent >= budget) {
    useBench.setState({
      runStatus: "budget cap reached — raise it to keep going",
    });
    return;
  }

  const runId = s.runId ?? `run-${Date.now().toString(36)}`;
  const round = s.round + 1;
  const cells = buildCells(round, runId);
  if (cells.length === 0) {
    useBench.setState({
      runStatus: "nothing to run (no models selected, or every selected week "
        + "is below the evidence floor)",
    });
    return;
  }

  aborter = new AbortController();
  useBench.getState().appendCells(cells);
  useBench.setState({ runId, round, running: true, runStatus: "" });
  void recordRun({
    id: runId,
    startedAt: Date.now(),
    promptVersion: s.promptVersion,
    budget,
    experiment: isExperiment(s.tuning),
  });

  const queue = cells[Symbol.iterator]();
  await Promise.all(
    Array.from({ length: Math.max(1, Number(s.concurrency)) },
      () => worker(queue, key)));

  useBench.setState({ running: false });
  const after = useBench.getState();
  if (after.spent >= budget) {
    useBench.setState({
      runStatus: `stopped at the budget cap ($${after.spent.toFixed(4)}). `
        + `Raise it to continue.`,
    });
  }
  maybeRefill();
}

/** Re-run one cell, leaving the rest of the feed alone. */
export async function rerunCell(cell: Cell): Promise<void> {
  const s = useBench.getState();
  const key = s.apiKey.trim() || (OFFLINE ? "offline" : "");
  if (!key) return;
  const clone: Cell = {
    ...cell,
    id: `${cell.id}-r${Date.now().toString(36)}`,
    status: { kind: "queued" },
    review: undefined,
    partialCopy: undefined,
  };
  useBench.getState().appendCells([clone]);
  aborter ??= new AbortController();
  await worker([clone][Symbol.iterator](), key);
}

async function worker(queue: Iterator<Cell>, key: string): Promise<void> {
  for (let next = queue.next(); !next.done; next = queue.next()) {
    const cell = next.value;
    const s = useBench.getState();
    if (aborter?.signal.aborted) return;

    if (s.spent >= Number(s.budget)) {
      finish(cell.id, { status: { kind: "failed", error: { kind: "budget" } } });
      continue;
    }

    useBench.getState().updateCell(cell.id, { status: { kind: "inflight" } });

    const dataset = s.datasets[cell.datasetId];
    if (!dataset) {
      finish(cell.id, {
        status: {
          kind: "failed",
          error: { kind: "network", detail: "the week was deleted mid-run" },
        },
      });
      continue;
    }

    const { digest, manifest, document } = documentFor(dataset, cell.deckMode, s.tuning);
    const model = s.models.find((m) => m.id === cell.modelId)
      ?? { id: cell.modelId, promptPricePerToken: 0, completionPricePerToken: 0 };

    try {
      const result = await withRateLimitRetries(() => generate({
        apiKey: key,
        model,
        system: currentPrompt(s),
        document,
        deck: cell.deckMode,
        temperature: cell.temperature,
        allowReasoning: s.reasoning,
        ...(aborter ? { signal: aborter.signal } : {}),
        base: API_BASE,
        onRelax: (rung) => useBench.getState().updateCell(cell.id, {
          status: { kind: "inflight", relaxedTo: rung },
        }),
      }), cell.id);

      useBench.getState().spend(result.usage.costUSD);

      if (!manifest) {
        // Prose mode: there is no deck to build, so a lint over the five
        // fields is the whole verdict.
        finish(cell.id, {
          review: result.review,
          status: {
            kind: "complete",
            deck: { weekEnding: digest.weekEnding, manifest: [], copy: [],
              archetype: archetypeFor(digest, s.tuning) },
            lint: checkDeck(result.review, digest, [], s.tuning),
            usage: result.usage,
          },
        });
        continue;
      }

      const lint = checkDeck(result.review, digest, manifest, s.tuning);
      const deck = buildDeck(digest, result.review, manifest,
        archetypeFor(digest, s.tuning));

      finish(cell.id, deck
        ? { review: result.review, status: { kind: "complete", deck, lint, usage: result.usage } }
        : {
          review: result.review,
          // What the model DID write, kept so a failure is diagnosable rather
          // than merely reported.
          partialCopy: result.review.cards ?? [],
          status: {
            kind: "incomplete",
            missing: missingSlots(result.review, manifest),
            lint,
            usage: result.usage,
          },
        });
    } catch (error) {
      if ((error as { name?: string })?.name === "AbortError") {
        finish(cell.id, { status: { kind: "failed", error: { kind: "aborted" } } });
        continue;
      }
      if (error instanceof OpenRouterError) {
        finish(cell.id, { status: { kind: "failed", error: error.benchError } });
        if (error.isFatal) {
          aborter?.abort();
          useBench.setState({
            autoRefill: false,
            runStatus: `run stopped: ${error.message}`,
          });
        }
        continue;
      }
      finish(cell.id, {
        status: {
          kind: "failed",
          error: {
            kind: "network",
            detail: String((error as { message?: string })?.message ?? error),
          },
        },
      });
    }
  }
}

function finish(id: string, patch: Partial<Cell>): void {
  useBench.getState().updateCell(id, patch);
  const cell = useBench.getState().cells.find((c) => c.id === id);
  if (cell) void recordCell(cell);
}

/**
 * 429 is the one status worth waiting out. Honour Retry-After when the provider
 * sent one; guessing over an explicit instruction is how a bench gets a key
 * rate-limited for the rest of the afternoon.
 */
async function withRateLimitRetries<T>(
  work: () => Promise<T>,
  cellId: string,
  attempts = 3,
): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await work();
    } catch (error) {
      const rateLimited = error instanceof OpenRouterError && error.isRateLimited;
      if (!rateLimited || attempt >= attempts - 1) throw error;
      const e = (error as OpenRouterError).benchError;
      const retryAfterMs = e.kind === "upstream" ? e.retryAfterMs : undefined;
      const delay = retryAfterMs ?? 1000 * 2 ** attempt;
      useBench.getState().updateCell(cellId, {
        status: { kind: "inflight", relaxedTo: 0 },
      });
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
}

/**
 * Auto-refill: sitting at the bottom of the feed keeps enqueuing rounds of the
 * same slate, with fresh sampling. That is what "an infinite list of models
 * doing the same review" means once it has to be paid for — so it is off by
 * default, bounded by the budget cap, and stops the moment you scroll away or
 * press Stop.
 */
export function maybeRefill(): void {
  const s = useBench.getState();
  if (!s.autoRefill || s.running) return;
  if (!s.sentinelVisible || s.cells.length === 0) return;
  if (aborter?.signal.aborted) return;
  if (s.spent >= Number(s.budget)) return;
  // A beat between rounds, so Stop and scrolling away are always reachable.
  setTimeout(() => {
    if (!useBench.getState().running) void runRound();
  }, 400);
}
