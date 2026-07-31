// The three ways of reading a run (0058).
//
//   Feed  — one card per result, grouped, virtualized so auto-refill can run
//           for as long as the budget allows.
//   Matrix — models down, prompt × temperature × week across. The view that
//           settles a choice once there are forty results.
//   Stack  — one card kind across every result at once. The fastest way to
//           judge voice, because the only variable left is the writer.

import { useEffect, useMemo, useRef } from "react";
import { useVirtualizer } from "@tanstack/react-virtual";
import { useShallow } from "zustand/react/shallow";

import type { Cell } from "@/core/types.ts";
import { CARD_KINDS } from "@/core/types.ts";
import { archetypeFor, manifestFor } from "@/core/composer.ts";
import { WrappedDeck } from "@/components/deck/WrappedDeck.tsx";
import { ResultCell } from "@/components/feed/ResultCell.tsx";
import { Badge } from "@/components/ui/primitives.tsx";
import {
  currentPrompt, digestOf, useBench, type GroupBy,
} from "@/store/index.ts";
import { maybeRefill, rerunCell } from "@/run/queue.ts";

const money = (n: number) => `$${n < 0.01 ? n.toFixed(5) : n.toFixed(4)}`;

const GROUP_KEY: Record<GroupBy, keyof Cell | null> = {
  dataset: "datasetName",
  model: "modelId",
  prompt: "promptVersion",
  flat: null,
};

function useCellContext() {
  return useBench(useShallow((s) => ({
    cells: s.cells,
    datasets: s.datasets,
    tuning: s.tuning,
    bodyMode: s.bodyMode,
    groupBy: s.groupBy,
    prompt: currentPrompt(s),
    updateCell: s.updateCell,
  })));
}

/** Ordered rows: pinned first, then grouped, with a heading between groups. */
type Row = { kind: "heading"; label: string } | { kind: "cell"; cell: Cell };

export function FeedView() {
  const { cells, datasets, tuning, bodyMode, groupBy, prompt, updateCell } =
    useCellContext();
  const parentRef = useRef<HTMLDivElement>(null);

  const rows = useMemo<Row[]>(() => {
    const key = GROUP_KEY[groupBy];
    const ordered = [...cells].sort((a, b) =>
      Number(b.pinned ?? false) - Number(a.pinned ?? false)
      || (key ? String(a[key]).localeCompare(String(b[key])) : 0));

    const out: Row[] = [];
    let last: string | null = null;
    for (const cell of ordered) {
      if (key) {
        const label = String(cell[key]);
        if (label !== last) {
          last = label;
          out.push({ kind: "heading", label });
        }
      }
      out.push({ kind: "cell", cell });
    }
    return out;
  }, [cells, groupBy]);

  // Virtualized: auto-refill is designed to grow the feed without bound, and
  // each cell renders five gradient cards. Without this the feature gets slow
  // at exactly the moment it becomes useful.
  const virtualizer = useVirtualizer({
    count: rows.length,
    getScrollElement: () => parentRef.current,
    estimateSize: (i) => (rows[i]?.kind === "heading" ? 34 : 520),
    overscan: 4,
  });

  return (
    <div ref={parentRef} data-testid="feed" className="h-full overflow-auto">
      <div className="relative w-full" style={{ height: virtualizer.getTotalSize() }}>
        {virtualizer.getVirtualItems().map((item) => {
          const row = rows[item.index];
          if (!row) return null;
          return (
            <div
              key={item.key}
              ref={virtualizer.measureElement}
              data-index={item.index}
              className="absolute left-0 top-0 w-full pb-3.5"
              style={{ transform: `translateY(${item.start}px)` }}
            >
              {row.kind === "heading" ? (
                <div className="border-b border-line pb-1 text-xs uppercase tracking-[0.08em] text-ink-dim">
                  {row.label}
                </div>
              ) : !datasets[row.cell.datasetId] ? (
                // A cell can outlive its week — deleted from the studio, or
                // restored from history before the fixtures finish loading.
                // Rendering a note beats throwing and taking the feed with it.
                <div className="rounded-card border border-line bg-panel p-2.5 text-xs text-ink-dim">
                  <span className="model-name font-mono">{row.cell.modelId}</span>
                  {" · "}the week “{row.cell.datasetName}” is no longer loaded
                </div>
              ) : (
                <ResultCell
                  cell={row.cell}
                  digest={digestOf(datasets[row.cell.datasetId]!)}
                  tuning={tuning}
                  prompt={prompt}
                  bodyMode={bodyMode}
                  onPin={(c) => updateCell(c.id, { pinned: !c.pinned })}
                  onKeep={(c) => updateCell(c.id, { kept: !c.kept })}
                  onRerun={(c) => void rerunCell(c)}
                />
              )}
            </div>
          );
        })}
      </div>
      <Sentinel />
    </div>
  );
}

/**
 * The auto-refill trigger. Two things it must have, both learned the hard way:
 * real height (a zero-area element never intersects) and a home INSIDE the
 * feed's own scroll container (an observer whose target sits outside the
 * scrolling element never fires when you reach the bottom).
 */
export function Sentinel() {
  const ref = useRef<HTMLDivElement>(null);
  const { autoRefill, spent, budget, cells } = useBench(useShallow((s) => ({
    autoRefill: s.autoRefill, spent: s.spent, budget: s.budget,
    cells: s.cells.length,
  })));

  useEffect(() => {
    const node = ref.current;
    if (!node) return;
    const observer = new IntersectionObserver((entries) => {
      useBench.setState({
        sentinelVisible: entries.some((e) => e.isIntersecting),
      });
      maybeRefill();
    }, { rootMargin: "300px" });
    observer.observe(node);
    return () => observer.disconnect();
  }, []);

  const label = spent >= Number(budget)
    ? "budget cap reached — raise it to keep going"
    : autoRefill
      ? "auto-refill is on: stay here and the slate runs again"
      : cells > 0
        ? "end of feed — turn on auto-refill to keep going"
        : "";

  return (
    <div ref={ref} data-testid="sentinel"
      className="mt-4 flex min-h-16 items-center justify-center border-t border-dashed border-line text-xs text-ink-dim">
      {label}
    </div>
  );
}

export function MatrixView() {
  const { cells } = useCellContext();
  const models = [...new Set(cells.map((c) => c.modelId))];
  const columns = [...new Set(cells.map(columnFor))];

  return (
    <div className="h-full overflow-auto">
      <table className="w-full border-collapse text-xs">
        <thead>
          <tr>
            <th className="sticky top-0 border border-line bg-panel p-2 text-left font-mono text-[11px]">
              model
            </th>
            {columns.map((column) => (
              <th key={column}
                className="sticky top-0 border border-line bg-panel p-2 text-left font-mono text-[11px]">
                {column}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {models.map((model) => (
            <tr key={model}>
              <th className="border border-line p-2 text-left font-mono text-[11px]">
                <span className="model-name">{model}</span>
              </th>
              {columns.map((column) => {
                const cell = cells.find(
                  (c) => c.modelId === model && columnFor(c) === column);
                return (
                  <td key={column} className="border border-line p-2 align-top">
                    <MatrixCell cell={cell} />
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function columnFor(cell: Cell): string {
  return `${cell.promptVersion} · t${cell.temperature} · ${cell.datasetName}`;
}

function MatrixCell({ cell }: { cell: Cell | undefined }) {
  if (!cell) return <span className="text-ink-dim">—</span>;
  if (cell.status.kind === "failed") {
    return <Badge tone="fail">failed</Badge>;
  }
  if (!cell.review) return <span className="text-ink-dim">{cell.status.kind}</span>;

  const essay = (cell.review.cards ?? []).find((c) => c.kind === "essay");
  const usage = cell.status.kind === "complete" || cell.status.kind === "incomplete"
    ? cell.status.usage
    : null;

  return (
    <div className="flex flex-col gap-1">
      <span className="font-semibold">{essay?.title ?? cell.review.headline}</span>
      <span>{cell.review.noticing}</span>
      {cell.status.kind === "incomplete"
        ? <Badge tone="fail">incomplete deck</Badge>
        : null}
      {usage ? (
        <span className="font-mono text-[10px] text-ink-dim">
          {usage.latencyMs}ms · {money(usage.costUSD)}
        </span>
      ) : null}
    </div>
  );
}

export function SlotStackView() {
  const { cells, datasets, tuning } = useCellContext();

  return (
    <div className="h-full overflow-auto">
      {CARD_KINDS.map((kind) => {
        const withKind = cells.filter((c) =>
          (c.review?.cards ?? []).some((card) => card.kind === kind));
        if (withKind.length === 0) return null;

        return (
          <section key={kind} className="mb-5">
            <h3 className="mb-2 border-b border-line pb-1 text-xs uppercase tracking-[0.08em] text-ink-dim">
              {kind}
            </h3>
            <div className="flex flex-col gap-2.5">
              {withKind.map((cell) => {
                const dataset = datasets[cell.datasetId];
                if (!dataset) return null;
                const digest = digestOf(dataset);
                const entry = manifestFor(digest, tuning).find((m) => m.kind === kind)
                  ?? { kind, numbers: [] };
                const copy = cell.review!.cards!.find((c) => c.kind === kind)!;
                return (
                  <div key={cell.id} className="rounded-card border border-line bg-panel">
                    <div className="flex items-baseline gap-2 border-b border-line px-2.5 py-2 text-xs">
                      <span className="model-name font-mono font-semibold">{cell.modelId}</span>
                      <span className="ml-auto font-mono text-[11px] text-ink-dim">
                        {cell.promptVersion} · {cell.datasetName}
                      </span>
                    </div>
                    <div className="p-2.5">
                      <WrappedDeck
                        deck={{
                          weekEnding: digest.weekEnding,
                          manifest: [entry],
                          copy: [copy],
                          archetype: cell.review!.archetype ?? archetypeFor(digest, tuning),
                        }}
                        digest={digest}
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          </section>
        );
      })}
    </div>
  );
}
