// Pinning a baseline and reading the diff (0058).
//
// "Did v11 beat v10?" is the question the bench exists for, and until now the
// answer came from reading two feeds and remembering. Pin one run, run again,
// and the change shows up per model and per card slot.

import { useEffect, useState } from "react";
import { useShallow } from "zustand/react/shallow";

import type { RunDiff } from "@/run/baseline.ts";
import { diffAgainstBaseline } from "@/run/baseline.ts";
import { allRuns, type RunRecord } from "@/run/history.ts";
import { Badge, Button, Muted, Select } from "@/components/ui/primitives.tsx";
import { useBench } from "@/store/index.ts";

export function BaselineBar() {
  const { runId, baselineRunId, cells, running, setUI } = useBench(useShallow((s) => ({
    runId: s.runId,
    baselineRunId: s.baselineRunId,
    cells: s.cells,
    running: s.running,
    setUI: s.setUI,
  })));
  const [runs, setRuns] = useState<RunRecord[]>([]);
  const [diff, setDiff] = useState<RunDiff | null>(null);

  useEffect(() => { void allRuns().then(setRuns); }, [runId, running]);

  useEffect(() => {
    if (!baselineRunId || cells.length === 0) return setDiff(null);
    void diffAgainstBaseline(baselineRunId, cells).then(setDiff);
  }, [baselineRunId, cells, running]);

  return (
    <section className="rounded-card border border-line bg-panel px-3 py-2">
      <div className="flex flex-wrap items-center gap-2 text-xs">
        <span className="uppercase tracking-[0.08em] text-ink-dim">Baseline</span>
        <Select
          aria-label="Baseline run"
          value={baselineRunId ?? ""}
          onChange={(e) => setUI({ baselineRunId: e.target.value || null })}
        >
          <option value="">none</option>
          {runs.map((run) => (
            <option key={run.id} value={run.id}>
              {new Date(run.startedAt).toLocaleString()} · {run.promptVersion}
              {run.experiment ? " · experiment" : ""}
            </option>
          ))}
        </Select>
        {runId && runId !== baselineRunId ? (
          <Button size="sm" variant="ghost"
            onClick={() => setUI({ baselineRunId: runId })}>
            Pin this run
          </Button>
        ) : null}
        {diff?.mixedAlgorithms ? (
          <Badge tone="warn" title="one side ran with tuned composer or lint constants">
            comparing across algorithms
          </Badge>
        ) : null}
      </div>

      {diff && diff.cells.length > 0 ? (
        <table className="mt-2 w-full border-collapse text-xs">
          <thead>
            <tr className="text-ink-dim">
              {["model", "week", "verdict", "slots changed", "Δ cost", "Δ latency"].map((h) => (
                <th key={h} className="border-b border-line px-1 py-1 text-left font-normal">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {diff.cells.map((row) => {
              const changed = row.slots.filter((s) => s.changed);
              return (
                <tr key={`${row.modelId}-${row.datasetName}`}>
                  <td className="border-b border-line px-1 py-1 font-mono">
                    <span className="model-name">{row.modelId}</span>
                  </td>
                  <td className="border-b border-line px-1 py-1">{row.datasetName}</td>
                  <td className="border-b border-line px-1 py-1">
                    {row.verdict === "now failing"
                      ? <Badge tone="fail">now failing</Badge>
                      : row.verdict === "now passing"
                        ? <Badge tone="ok">now passing</Badge>
                        : <span className="text-ink-dim">{row.verdict}</span>}
                  </td>
                  <td className="border-b border-line px-1 py-1"
                    title={changed.map((s) => `${s.kind}:\n  was: ${s.before}\n  now: ${s.after}`).join("\n\n")}>
                    {changed.length
                      ? changed.map((s) => s.kind).join(", ")
                      : <span className="text-ink-dim">none</span>}
                  </td>
                  <td className="border-b border-line px-1 py-1 font-mono">
                    {row.costDeltaUSD >= 0 ? "+" : ""}{row.costDeltaUSD.toFixed(5)}
                  </td>
                  <td className="border-b border-line px-1 py-1 font-mono">
                    {row.latencyDeltaMs >= 0 ? "+" : ""}{row.latencyDeltaMs}ms
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      ) : baselineRunId ? (
        <Muted className="mt-1">
          Nothing to compare yet — run the slate again and the difference lands here.
        </Muted>
      ) : null}
    </section>
  );
}
