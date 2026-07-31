// Run baselines (0058).
//
// The reason the bench exists is to answer "did v11 beat v10?", and reading two
// feeds back to back answers it with a feeling. Pin a run as the baseline, run
// again, and this diffs them where the difference actually lives: per model,
// per card slot.
//
// Deliberately NOT a scoring system. It reports what changed — the copy, the
// verdict, the cost — and leaves the judgement to the person reading it, the
// same way the feed does.

import type { Cell, CardKind } from "../core/types.ts";
import { CARD_KINDS } from "../core/types.ts";
import { cellsForRun } from "./history.ts";

export interface SlotDiff {
  kind: CardKind;
  before: string | null;
  after: string | null;
  changed: boolean;
}

export interface CellDiff {
  modelId: string;
  datasetName: string;
  /** How the run's verdict moved: a deck that now fails is the headline. */
  verdict: "unchanged" | "now failing" | "now passing" | "appeared" | "disappeared";
  beforeStatus: string | null;
  afterStatus: string | null;
  costDeltaUSD: number;
  latencyDeltaMs: number;
  slots: SlotDiff[];
}

export interface RunDiff {
  baselineRunId: string;
  runId: string;
  /** True when either side was produced with tuned constants (0058). */
  mixedAlgorithms: boolean;
  cells: CellDiff[];
}

const key = (cell: Cell) => `${cell.modelId}::${cell.datasetName}::${cell.promptVersion}`;

function statusLabel(cell: Cell | undefined): string | null {
  if (!cell) return null;
  return cell.status.kind;
}

function copyFor(cell: Cell | undefined, kind: CardKind): string | null {
  const card = (cell?.review?.cards ?? []).find((c) => c.kind === kind);
  return card ? `${card.title} — ${card.caption}` : null;
}

function usageOf(cell: Cell | undefined) {
  if (!cell) return null;
  return cell.status.kind === "complete" || cell.status.kind === "incomplete"
    ? cell.status.usage
    : null;
}

export function diffCells(baseline: Cell[], current: Cell[]): CellDiff[] {
  const before = new Map(baseline.map((c) => [key(c), c]));
  const after = new Map(current.map((c) => [key(c), c]));

  const diffs: CellDiff[] = [];
  for (const id of new Set([...before.keys(), ...after.keys()])) {
    const a = before.get(id);
    const b = after.get(id);
    const source = b ?? a;
    if (!source) continue;

    const aFailed = a ? a.status.kind !== "complete" : null;
    const bFailed = b ? b.status.kind !== "complete" : null;

    let verdict: CellDiff["verdict"] = "unchanged";
    if (!a) verdict = "appeared";
    else if (!b) verdict = "disappeared";
    else if (aFailed === false && bFailed === true) verdict = "now failing";
    else if (aFailed === true && bFailed === false) verdict = "now passing";

    const usageA = usageOf(a);
    const usageB = usageOf(b);

    diffs.push({
      modelId: source.modelId,
      datasetName: source.datasetName,
      verdict,
      beforeStatus: statusLabel(a),
      afterStatus: statusLabel(b),
      costDeltaUSD: (usageB?.costUSD ?? 0) - (usageA?.costUSD ?? 0),
      latencyDeltaMs: (usageB?.latencyMs ?? 0) - (usageA?.latencyMs ?? 0),
      slots: CARD_KINDS.map((kind) => {
        const beforeCopy = copyFor(a, kind);
        const afterCopy = copyFor(b, kind);
        return {
          kind,
          before: beforeCopy,
          after: afterCopy,
          changed: beforeCopy !== afterCopy,
        };
      }).filter((slot) => slot.before !== null || slot.after !== null),
    });
  }

  // Regressions first: a deck that used to build and now does not is the one
  // thing you would want to see without scrolling.
  const rank: Record<CellDiff["verdict"], number> = {
    "now failing": 0, "now passing": 1, appeared: 2, disappeared: 3, unchanged: 4,
  };
  return diffs.sort((x, y) => rank[x.verdict] - rank[y.verdict]
    || x.modelId.localeCompare(y.modelId));
}

export async function diffAgainstBaseline(
  baselineRunId: string,
  current: Cell[],
): Promise<RunDiff> {
  const baseline = await cellsForRun(baselineRunId);
  return {
    baselineRunId,
    runId: current[0]?.runId ?? "",
    mixedAlgorithms: baseline.some((c) => c.experiment)
      !== current.some((c) => c.experiment),
    cells: diffCells(baseline, current),
  };
}
