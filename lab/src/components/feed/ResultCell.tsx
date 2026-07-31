// One result in the feed (0058).
//
// The badges are where the bench refuses to flatter: an incomplete deck is what
// production calls a FAILED week (0056), and saying so is more useful than
// quietly filling the slot from the template the way the app used to — which is
// exactly how a dead model path stayed invisible for a release.

import { memo } from "react";

import type { Cell, WeeklyDigest } from "@/core/types.ts";
import { archetypeFor, manifestFor } from "@/core/composer.ts";
import { describe } from "@/core/openrouter.ts";
import { lintBadges } from "@/core/lint.ts";
import { requestBody } from "@/core/request.ts";
import { renderDocument } from "@/core/document.ts";
import { PartialDeck, WrappedDeck } from "@/components/deck/WrappedDeck.tsx";
import { Badge, Button } from "@/components/ui/primitives.tsx";
import type { BodyMode } from "@/store/index.ts";
import { cn } from "@/lib/utils.ts";
import type { Tuning } from "@/core/types.ts";

const money = (n: number) => `$${n < 0.01 ? n.toFixed(5) : n.toFixed(4)}`;

export interface ResultCellProps {
  cell: Cell;
  digest: WeeklyDigest;
  tuning: Tuning;
  prompt: string;
  bodyMode: BodyMode;
  onPin: (cell: Cell) => void;
  onKeep: (cell: Cell) => void;
  onRerun: (cell: Cell) => void;
}

function Badges({ cell }: { cell: Cell }) {
  const badges = [];

  if (cell.experiment) {
    badges.push(
      <Badge key="experiment" tone="warn"
        title="a composer gate or lint cap differs from the app's constant">
        not the app’s algorithm
      </Badge>,
    );
  }

  if (cell.status.kind === "incomplete") {
    badges.push(
      <Badge key="incomplete" tone="fail"
        title="CardDeck.build returns nil when a manifest slot is unfilled (0056)">
        production would fail · missing {cell.status.missing.join(", ")}
      </Badge>,
    );
  }

  const lint = cell.status.kind === "complete" || cell.status.kind === "incomplete"
    ? cell.status.lint
    : null;
  if (lint) {
    const labels = lintBadges(lint);
    if (labels.length === 0 && cell.status.kind === "complete") {
      badges.push(<Badge key="clean" tone="ok">clean</Badge>);
    }
    for (const label of labels) {
      badges.push(<Badge key={label} tone="warn">{label}</Badge>);
    }
  }

  if (cell.status.kind === "inflight" && cell.status.relaxedTo) {
    badges.push(
      <Badge key="relaxed" tone="warn"
        title="the routing ladder had to give up a parameter to find an endpoint">
        relaxed ×{cell.status.relaxedTo}
      </Badge>,
    );
  }

  return <div className="flex flex-wrap gap-1.5">{badges}</div>;
}

function Prose({ cell }: { cell: Cell }) {
  const review = cell.review;
  if (!review) return null;
  return (
    <div className="text-sm">
      <p className="my-0.5">{review.headline}</p>
      {review.changed.length > 0 ? (
        <>
          <h4 className="mb-0.5 mt-2 text-[11px] uppercase tracking-[0.08em] text-ink-dim">changed</h4>
          <ul className="ml-4 list-disc">
            {review.changed.map((line, i) => <li key={i}>{line}</li>)}
          </ul>
        </>
      ) : null}
      {review.steady.length > 0 ? (
        <>
          <h4 className="mb-0.5 mt-2 text-[11px] uppercase tracking-[0.08em] text-ink-dim">steady</h4>
          <ul className="ml-4 list-disc">
            {review.steady.map((line, i) => <li key={i}>{line}</li>)}
          </ul>
        </>
      ) : null}
      <h4 className="mb-0.5 mt-2 text-[11px] uppercase tracking-[0.08em] text-ink-dim">noticing</h4>
      <p className="my-0.5">{review.noticing}</p>
    </div>
  );
}

export const ResultCell = memo(function ResultCell({
  cell, digest, tuning, prompt, bodyMode, onPin, onKeep, onRerun,
}: ResultCellProps) {
  const usage = cell.status.kind === "complete" || cell.status.kind === "incomplete"
    ? cell.status.usage
    : null;

  const copyRequest = () => {
    const manifest = cell.deckMode ? manifestFor(digest, tuning) : null;
    void navigator.clipboard?.writeText(JSON.stringify({
      request: requestBody({
        model: cell.modelId,
        system: prompt,
        document: renderDocument(digest, manifest, tuning),
        deck: cell.deckMode,
        temperature: cell.temperature,
        allowReasoning: true,
      }),
      response: cell.review ?? null,
    }, null, 2));
  };

  return (
    <article
      data-testid="result-cell"
      data-status={cell.status.kind}
      className={cn(
        "flex flex-col overflow-hidden rounded-card border bg-panel",
        cell.pinned ? "border-accent" : "border-line",
        cell.kept && "shadow-[inset_3px_0_0_var(--color-good)]",
      )}
    >
      <header className="flex items-baseline gap-2 border-b border-line px-2.5 py-2 text-xs">
        <span className="model-name overflow-hidden text-ellipsis whitespace-nowrap font-mono font-semibold">
          {cell.modelId}
        </span>
        <span className="ml-auto whitespace-nowrap font-mono text-[11px] text-ink-dim">
          {[cell.promptVersion, `t${cell.temperature}`, cell.datasetName,
            cell.round > 1 ? `#${cell.round}` : null].filter(Boolean).join(" · ")}
        </span>
      </header>

      <div className="flex flex-col gap-2.5 p-2.5">
        {cell.status.kind === "queued" || cell.status.kind === "inflight" ? (
          <div className="p-2.5 text-sm text-ink-dim">
            {cell.status.kind === "queued" ? "queued" : "generating…"}
          </div>
        ) : null}

        {cell.status.kind === "failed" ? (
          <div className="whitespace-pre-wrap break-words p-2.5 font-mono text-[11px] text-bad">
            {describe(cell.status.error)}
          </div>
        ) : null}

        {cell.review ? (
          <>
            <Badges cell={cell} />
            {bodyMode === "raw" ? (
              <pre className="max-h-80 overflow-auto whitespace-pre-wrap break-words font-mono text-[11px]">
                {JSON.stringify(cell.review, null, 2)}
              </pre>
            ) : null}
            {bodyMode === "prose" || cell.status.kind === "incomplete" ? (
              <Prose cell={cell} />
            ) : null}
            {bodyMode === "deck" && cell.status.kind === "complete" ? (
              <WrappedDeck deck={cell.status.deck} digest={digest} />
            ) : null}
            {bodyMode === "deck" && cell.status.kind === "incomplete" && cell.partialCopy ? (
              <PartialDeck
                copy={cell.partialCopy}
                manifest={manifestFor(digest, tuning)}
                digest={digest}
                archetype={cell.review.archetype ?? archetypeFor(digest, tuning)}
              />
            ) : null}
          </>
        ) : null}
      </div>

      <footer className="mt-auto flex flex-wrap items-center gap-2 border-t border-line px-2.5 py-2 font-mono text-[11px] text-ink-dim">
        {usage ? (
          <>
            <span>{usage.latencyMs}ms</span>
            <span>
              {usage.promptTokens}+{usage.completionTokens}
              {usage.reasoningTokens ? ` (${usage.reasoningTokens} think)` : ""}
            </span>
            <span title={usage.costWasReported
              ? "reported by OpenRouter"
              : "computed from catalog prices; OpenRouter did not report usage.cost"}>
              {money(usage.costUSD)}{usage.costWasReported ? "" : " (est)"}
            </span>
          </>
        ) : null}
        <Button size="sm" variant="ghost" onClick={() => onPin(cell)}>pin</Button>
        <Button size="sm" variant="ghost" onClick={() => onKeep(cell)}>keep</Button>
        <Button size="sm" variant="ghost" onClick={() => onRerun(cell)}>re-roll</Button>
        <Button size="sm" variant="ghost" onClick={copyRequest}>copy</Button>
      </footer>
    </article>
  );
});
