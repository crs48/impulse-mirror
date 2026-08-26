// The Review Bench (0058).
//
// Served from lab/, but the prompts and fixtures come from the REPO through the
// Vite plugin — edit review-prompt-v11.txt in your editor, reload, run. No
// build of the app, no rebuild of the phone, no simulator.

import { useEffect, useMemo, useState } from "react";
import { useShallow } from "zustand/react/shallow";

import type { Dataset, WeeklyDigest } from "@/core/types.ts";
import { meetsEvidenceFloor, rowsFromDigest, priorCountsFromDigest, totalReaches } from "@/core/digest.ts";
import { manifestFor } from "@/core/composer.ts";
import { previewDocument } from "@/core/document.ts";
import { WeeklyDigestSchema } from "@/core/schemas.ts";
import { FeedView, MatrixView, SlotStackView } from "@/components/feed/Feed.tsx";
import { BaselineBar } from "@/components/feed/BaselineBar.tsx";
import { Rail } from "@/components/rail/Rail.tsx";
import { Studio } from "@/components/studio/Studio.tsx";
import { Badge, Button, Muted, Select, ToggleGroup } from "@/components/ui/primitives.tsx";
import {
  activeDatasets, currentPrompt, digestOf, loadSessionKey, primaryDataset,
  runIsExperiment, useBench, type GroupBy, type View,
} from "@/store/index.ts";
import { refreshCatalog } from "@/run/catalog.ts";
import { OFFLINE } from "@/run/mode.ts";
import { readFromRepo } from "@/lib/repo.ts";
import { cn } from "@/lib/utils.ts";

/**
 * DigestFixtures.families, mirrored. Eighteen strings that move about once a
 * quarter; conformance.ts reads the directory itself, so a fixture added there
 * but not here fails loudly rather than silently.
 */
const FIXTURE_NAMES = [
  "freeform-week", "freeform-terse-week", "freeform-essay-week",
  "freeform-scattered-week",
  "saga-week-1", "saga-week-2", "saga-week-3", "saga-week-4",
  "heavy-week", "light-week", "big-change", "steady-week", "steady-week-2",
  "first-week", "thin-week", "short-answers-week",
  "absurd-week", "hostile-labels",
];

/**
 * Probe for prompt versions rather than keeping a list. Three consecutive
 * misses ends it, so adding review-prompt-v11.txt makes it appear on reload
 * with no code change anywhere — the fastest part of the loop.
 */
async function loadPrompts(): Promise<Record<string, string>> {
  const prompts: Record<string, string> = {};
  let misses = 0;
  for (let n = 1; n <= 40 && misses < 3; n++) {
    const text = await readFromRepo(
      `ImpulseMirror/Review/Prompts/review-prompt-v${n}.txt`);
    if (text === null) { misses += 1; continue; }
    prompts[`v${n}`] = text;
    misses = 0;
  }
  return prompts;
}

async function loadFixtures(): Promise<Dataset[]> {
  const loaded = await Promise.all(FIXTURE_NAMES.map(async (name) => {
    const text = await readFromRepo(`ImpulseMirror/Review/Fixtures/${name}.json`);
    if (text === null) return null;
    const parsed = WeeklyDigestSchema.safeParse(JSON.parse(text));
    if (!parsed.success) return null;
    const digest = parsed.data as WeeklyDigest;
    const dataset: Dataset = {
      id: name,
      name,
      kind: "fixture",
      rows: rowsFromDigest(digest),
      weekEnding: digest.weekEnding,
      firstWeek: Boolean(digest.firstWeek),
      lastHeadline: digest.lastHeadline ?? null,
      priorCounts: priorCountsFromDigest(digest),
    };
    return dataset;
  }));
  return loaded.filter((d): d is Dataset => d !== null);
}

export function App() {
  const [booted, setBooted] = useState(false);
  const [studioFor, setStudioFor] = useState<Dataset | null>(null);

  useEffect(() => {
    loadSessionKey();
    void (async () => {
      const [prompts, fixtures] = await Promise.all([loadPrompts(), loadFixtures()]);
      const s = useBench.getState();
      s.setPromptsOnDisk(prompts);
      if (!prompts[s.promptVersion]) {
        s.setPromptVersion(Object.keys(prompts).pop() ?? "");
      }
      for (const fixture of fixtures) s.upsertDataset(fixture);
      if (!s.primaryId || !useBench.getState().datasets[s.primaryId]) {
        const first = fixtures[0];
        if (first) {
          useBench.getState().setPrimary(first.id);
          if (useBench.getState().activeIds.length === 0) {
            useBench.getState().toggleDataset(first.id);
          }
        }
      }
      setBooted(true);
      if (useBench.getState().apiKey || OFFLINE) void refreshCatalog();
    })();
  }, []);

  const hideLabels = useBench((s) => s.hideLabels);

  return (
    <div className={cn("flex h-full flex-col", hideLabels && "anonymous")}>
      <TopBar onOpenStudio={setStudioFor} />
      <div className="flex min-h-0 flex-1">
        <Rail />
        <main className="flex min-h-0 min-w-0 flex-1 flex-col gap-3.5 overflow-hidden p-3.5">
          {booted ? <Preview /> : <Muted>reading prompts and fixtures…</Muted>}
          <FloorNote />
          <BaselineBar />
          <Views />
        </main>
      </div>
      <Studio dataset={studioFor} open={studioFor !== null}
        onClose={() => setStudioFor(null)} />
    </div>
  );
}

function TopBar({ onOpenStudio }: { onOpenStudio: (dataset: Dataset) => void }) {
  const s = useBench(useShallow((state) => ({
    datasets: state.datasets,
    activeIds: state.activeIds,
    view: state.view,
    groupBy: state.groupBy,
    bodyMode: state.bodyMode,
    spent: state.spent,
    budget: state.budget,
    primaryId: state.primaryId,
    experiment: runIsExperiment(state),
    toggleDataset: state.toggleDataset,
    setUI: state.setUI,
  })));

  return (
    <header className="z-20 flex shrink-0 flex-wrap items-center gap-5 border-b border-line bg-panel px-4 py-2.5">
      <div className="flex flex-col leading-tight">
        <strong>Review Bench</strong>
        <span className="text-[11px] text-ink-dim">
          {OFFLINE
            ? "OFFLINE: talking to the stand-in, not OpenRouter"
            : "document + request body match the app"}
        </span>
        <a href="#/packs" className="text-[11px] text-ink-dim hover:text-accent">
          Pack preview →
        </a>
      </div>

      <div className="flex min-w-0 flex-1 items-center gap-2">
        <span className="text-[11px] uppercase tracking-[0.08em] text-ink-dim">Week</span>
        <div className="flex gap-1.5 overflow-x-auto pb-0.5">
          {Object.values(s.datasets).map((dataset) => (
            <button
              key={dataset.id}
              type="button"
              title={dataset.kind === "saved"
                ? "saved locally — click to select, double-click to edit"
                : "repo fixture — double-click to fork into an editable copy"}
              className={cn(
                "whitespace-nowrap rounded-full border px-2.5 py-1 text-xs",
                s.activeIds.includes(dataset.id)
                  ? "border-accent bg-accent font-semibold text-[#0a0d14]"
                  : "border-line bg-panel-2",
                dataset.kind === "saved" && "border-dashed",
              )}
              onClick={() => s.toggleDataset(dataset.id)}
              onDoubleClick={() => onOpenStudio(
                dataset.kind === "saved"
                  ? dataset
                  : { ...dataset, id: `ds-${Date.now().toString(36)}`,
                      name: `${dataset.name} (fork)`, kind: "saved" })}
            >
              {dataset.name}
            </button>
          ))}
        </div>
        <Button variant="ghost" onClick={() => {
          const dataset = s.primaryId ? s.datasets[s.primaryId] : undefined;
          if (dataset) {
            onOpenStudio(dataset.kind === "saved" ? dataset : {
              ...dataset, id: `ds-${Date.now().toString(36)}`,
              name: `${dataset.name} (fork)`, kind: "saved",
            });
          }
        }}>Studio…</Button>
      </div>

      {s.experiment ? <Badge tone="warn">experiment</Badge> : null}

      <label className="flex items-center gap-1.5 text-[11px] uppercase tracking-[0.08em] text-ink-dim">
        group
        <Select
          aria-label="Group the feed by"
          className="text-xs normal-case tracking-normal"
          value={s.groupBy}
          onChange={(e) => s.setUI({ groupBy: e.target.value as GroupBy })}
        >
          <option value="dataset">by week</option>
          <option value="model">by model</option>
          <option value="prompt">by prompt</option>
          <option value="flat">flat</option>
        </Select>
      </label>

      <ToggleGroup<View>
        label="View"
        value={s.view}
        onChange={(view) => s.setUI({ view })}
        options={[
          { value: "feed", label: "Feed" },
          { value: "matrix", label: "Matrix" },
          { value: "stack", label: "Slot stack" },
        ]}
      />

      <ToggleGroup
        label="Body"
        value={s.bodyMode}
        onChange={(bodyMode) => s.setUI({ bodyMode })}
        options={[
          { value: "deck", label: "Deck" },
          { value: "prose", label: "Prose" },
          { value: "raw", label: "JSON" },
        ]}
      />

      <div className="text-right font-mono text-[13px]">
        <output data-testid="spend">${s.spent.toFixed(4)}</output>
        <span className="block text-[11px] text-ink-dim">
          of ${Number(s.budget).toFixed(2)}
        </span>
      </div>
    </header>
  );
}

function Preview() {
  const { dataset, deckMode, tuning } = useBench(useShallow((s) => ({
    dataset: primaryDataset(s),
    deckMode: s.deckMode,
    tuning: s.tuning,
    // currentPrompt is read for the estimate, not here, but subscribing keeps
    // the token count honest when the prompt is edited.
    prompt: currentPrompt(s),
  })));

  const rendered = useMemo(() => {
    if (!dataset) return null;
    const digest = digestOf(dataset);
    const manifest = manifestFor(digest, tuning);
    const document = previewDocument(digest, manifest, deckMode, tuning);
    return { digest, document, rows: (digest.reachLog ?? []).length };
  }, [dataset, deckMode, tuning]);

  if (!rendered || !dataset) return null;

  return (
    <details className="rounded-card border border-line bg-panel px-3 py-2">
      <summary className="cursor-pointer text-xs">
        Document preview{" "}
        <span className="text-ink-dim" data-testid="preview-stats">
          {dataset.name} · {rendered.rows} log rows ·{" "}
          ~{Math.round(rendered.document.length / 4)} tokens
          {rendered.rows > tuning.maxLogRows
            ? ` · ${rendered.rows - tuning.maxLogRows} rows truncated by maxLogRows`
            : ""}
        </span>
      </summary>
      <pre data-testid="preview-doc"
        className="max-h-[45vh] overflow-auto whitespace-pre-wrap break-words font-mono text-[11px] leading-relaxed">
        {rendered.document}
      </pre>
    </details>
  );
}

function FloorNote() {
  // Same rule as the rail: select stable references, filter in a memo. A
  // freshly-allocated array inside the selector loops React forever.
  const { datasets, activeIds, tuning } = useBench(useShallow((s) => ({
    datasets: s.datasets, activeIds: s.activeIds, tuning: s.tuning,
  })));
  const below = useMemo(
    () => activeDatasets({ datasets, activeIds } as never)
      .filter((d) => !meetsEvidenceFloor(digestOf(d), tuning)),
    [datasets, activeIds, tuning],
  );
  if (below.length === 0) return null;

  return (
    <div data-testid="floor-note"
      className="rounded-card border border-warn p-2.5 text-sm text-warn">
      {below.map((d) => (
        <p key={d.id}>
          {d.name} is below the evidence floor: {totalReaches(digestOf(d))} reaches
          {" < "}{tuning.evidenceFloor}. The app would say nothing at all for this
          week, so the bench will not generate it either. That is the correct
          behaviour, not a bug.
        </p>
      ))}
    </div>
  );
}

function Views() {
  const view = useBench((s) => s.view);
  return (
    <div className="min-h-0 flex-1">
      {view === "feed" ? <FeedView /> : null}
      {view === "matrix" ? <MatrixView /> : null}
      {view === "stack" ? <SlotStackView /> : null}
    </div>
  );
}

