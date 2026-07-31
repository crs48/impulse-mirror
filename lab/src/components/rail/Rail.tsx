// The left rail: key, models, prompt, parameters, run (0058).

import { useMemo } from "react";
import { useShallow } from "zustand/react/shallow";

import {
  Badge, Button, Checkbox, Input, Muted, NumberInput, SectionHeading, Select,
  Textarea,
} from "@/components/ui/primitives.tsx";
import {
  currentPrompt, promptIsEdited, runIsExperiment, useBench,
} from "@/store/index.ts";
import { estimateRound } from "@/run/estimate.ts";
import { refreshCatalog } from "@/run/catalog.ts";
import { abortRun, runRound } from "@/run/queue.ts";
import { IS_DEV_SERVER, keyIsUsable, OFFLINE } from "@/run/mode.ts";
import { writeToRepo } from "@/lib/repo.ts";
import { downloadText } from "@/lib/download.ts";

function Section({ title, extra, children }: {
  title: string;
  extra?: React.ReactNode;
  children: React.ReactNode;
}) {
  return (
    <section className="mb-6">
      <SectionHeading>
        {title} {extra ? <span className="font-normal normal-case text-ink-dim">{extra}</span> : null}
      </SectionHeading>
      {children}
    </section>
  );
}

function KeyPanel() {
  const { apiKey, sessionOnly, setKey } = useBench(useShallow((s) => ({
    apiKey: s.apiKey, sessionOnly: s.sessionOnly, setKey: s.setKey,
  })));
  const blocked = !keyIsUsable(apiKey.length > 0);

  return (
    <Section title="Key">
      <Input
        type="password"
        autoComplete="off"
        spellCheck={false}
        placeholder="sk-or-…"
        value={apiKey}
        aria-label="OpenRouter API key"
        onChange={(e) => {
          setKey(e.target.value);
          if (e.target.value) void refreshCatalog();
        }}
      />
      <Checkbox
        checked={sessionOnly}
        onChange={(e) => setKey(apiKey, e.target.checked)}
      >
        session only
      </Checkbox>

      {blocked ? (
        // The rule that keeps the credential away from the dev-time dependency
        // tree, made mechanical rather than left as a convention.
        <div
          data-testid="dev-server-warning"
          className="mt-2 rounded-card border border-bad p-2.5 text-xs text-bad"
        >
          The dev server relaxes <code>script-src</code> for HMR, and that policy
          is what protects this key. Run real models from the build instead:
          <code className="mt-1 block font-mono">pnpm build &amp;&amp; pnpm preview</code>
          Clear the key, or open with <code>?fake=1</code>, to keep working here.
        </div>
      ) : (
        <Muted>
          Stays in this browser. Use a dedicated key with a credit limit.
        </Muted>
      )}
    </Section>
  );
}

function ModelSlate() {
  const s = useBench(useShallow((state) => ({
    models: state.models,
    search: state.modelSearch,
    structuredOnly: state.structuredOnly,
    selected: state.selectedModels,
    slates: state.slates,
    error: state.catalogError,
    loading: state.catalogLoading,
    setModelSearch: state.setModelSearch,
    setStructuredOnly: state.setStructuredOnly,
    toggleModel: state.toggleModel,
    setSelectedModels: state.setSelectedModels,
    saveSlate: state.saveSlate,
  })));

  const visible = useMemo(() => {
    const search = s.search.trim().toLowerCase();
    return s.models
      .filter((m) => !s.structuredOnly || m.supportsStructuredOutputs)
      .filter((m) => !search || m.id.toLowerCase().includes(search)
        || m.name.toLowerCase().includes(search))
      .sort((a, b) => a.completionPricePerToken - b.completionPricePerToken)
      .slice(0, 400);
  }, [s.models, s.search, s.structuredOnly]);

  // A saved slate can name a model the live catalog no longer has. Showing it
  // struck through beats a 400 nobody expected halfway through a run.
  const known = new Set(s.models.map((m) => m.id));
  const retired = s.selected.filter((id) => !known.has(id));

  return (
    <Section
      title="Models"
      extra={s.loading ? "(loading…)" : `${s.selected.length} of ${visible.length}`}
    >
      <Input
        type="search"
        placeholder="search the catalog"
        value={s.search}
        aria-label="Search the model catalog"
        onChange={(e) => s.setModelSearch(e.target.value)}
      />
      <Checkbox
        checked={s.structuredOnly}
        onChange={(e) => s.setStructuredOnly(e.target.checked)}
      >
        structured outputs only
      </Checkbox>

      {s.error ? <Muted className="text-bad">{s.error}</Muted> : null}

      <div className="my-1.5 max-h-64 overflow-y-auto rounded-card border border-line p-1">
        {retired.map((id) => (
          <label key={id}
            className="flex items-baseline gap-1.5 rounded p-1 text-xs opacity-50 line-through"
            title="not in the live catalog">
            <input type="checkbox" checked readOnly
              className="accent-accent"
              onClick={() => s.toggleModel(id)} />
            <span className="flex-1 truncate font-mono">{id}</span>
            <span className="font-mono text-[11px] text-ink-dim">retired</span>
          </label>
        ))}
        {visible.map((model) => (
          <label key={model.id}
            className="flex items-baseline gap-1.5 rounded p-1 text-xs hover:bg-panel-2"
            title={model.name}>
            <input
              type="checkbox"
              className="accent-accent"
              checked={s.selected.includes(model.id)}
              onChange={() => s.toggleModel(model.id)}
            />
            <span className="flex-1 truncate font-mono">{model.id}</span>
            <span className="font-mono text-[11px] text-ink-dim"
              title="completion price per million tokens · context length">
              ${(model.completionPricePerToken * 1e6).toFixed(2)}/M
              {model.contextLength ? ` · ${Math.round(model.contextLength / 1000)}k` : ""}
            </span>
          </label>
        ))}
      </div>

      <div className="flex flex-wrap items-center gap-2">
        <Select
          aria-label="Saved slates"
          value=""
          onChange={(e) => {
            const slate = s.slates[e.target.value];
            if (slate) s.setSelectedModels(slate);
          }}
        >
          <option value="">slates…</option>
          {Object.keys(s.slates).map((name) => (
            <option key={name} value={name}>{name}</option>
          ))}
        </Select>
        <Button variant="ghost" onClick={() => {
          const name = prompt("slate name");
          if (name) s.saveSlate(name);
        }}>
          Save slate
        </Button>
      </div>
    </Section>
  );
}

function PromptPanel() {
  // Selectors must not allocate. useSyncExternalStore compares the snapshot by
  // reference, so `Object.keys(...)` inside one is a fresh array on every read
  // and React loops forever. Select stable references; derive in the component.
  const onDisk = useBench((state) => state.promptsOnDisk);
  const s = useBench(useShallow((state) => ({
    version: state.promptVersion,
    text: currentPrompt(state),
    edited: promptIsEdited(state),
    setPromptVersion: state.setPromptVersion,
    setPromptDraft: state.setPromptDraft,
    revertPrompt: state.revertPrompt,
    setPromptsOnDisk: state.setPromptsOnDisk,
  })));
  const versions = useMemo(() => Object.keys(onDisk), [onDisk]);
  const [status, setStatus] = useStatus();

  const save = async () => {
    const path = `AttentionMirror/Review/Prompts/review-prompt-${s.version}.txt`;
    const result = await writeToRepo(path, s.text);
    if (result.ok) {
      const store = useBench.getState();
      store.setPromptsOnDisk({ ...store.promptsOnDisk, [s.version]: s.text });
      setStatus(`wrote ${path}`);
    } else {
      setStatus(`could not write (${result.detail}). Use Download instead.`);
    }
  };

  const fork = () => {
    const numbers = versions.map((v) => Number(v.slice(1))).filter(Number.isFinite);
    const next = `v${Math.max(0, ...numbers) + 1}`;
    const store = useBench.getState();
    store.setPromptsOnDisk({ ...store.promptsOnDisk, [next]: s.text });
    store.setPromptDraft(next, s.text);
    store.setPromptVersion(next);
    setStatus(`${next} exists only in this browser until you save it to the repo`);
  };

  return (
    <Section title="Prompt">
      <div className="flex flex-wrap items-center gap-2">
        <Select
          aria-label="Prompt version"
          value={s.version}
          onChange={(e) => s.setPromptVersion(e.target.value)}
        >
          {versions.map((v) => <option key={v} value={v}>{v}</option>)}
        </Select>
        <Button variant="ghost" onClick={fork}>Fork…</Button>
      </div>

      <Textarea
        rows={10}
        className="mt-1.5"
        aria-label="System prompt"
        value={s.text}
        onChange={(e) => s.setPromptDraft(s.version, e.target.value)}
      />

      <div className="flex flex-wrap gap-2">
        <Button variant="ghost" onClick={() => void save()}>Save to repo</Button>
        <Button variant="ghost" onClick={() =>
          downloadText(`review-prompt-${s.version}.txt`, s.text)}>Download</Button>
        <Button variant="ghost" onClick={() => s.revertPrompt(s.version)}>Revert</Button>
      </div>
      <Muted>
        {status || (s.edited
          ? `${s.version} edited in the browser — save it to the repo before it counts as a version`
          : `${s.version} as on disk`)}
      </Muted>
    </Section>
  );
}

function useStatus(): [string, (s: string) => void] {
  const [status, setStatus] = useMemo(() => {
    let value = "";
    const listeners = new Set<(s: string) => void>();
    return [value, (next: string) => {
      value = next;
      listeners.forEach((l) => l(next));
    }] as [string, (s: string) => void];
  }, []);
  return [status, setStatus];
}

function ParametersPanel() {
  const s = useBench(useShallow((state) => ({
    temperature: state.temperature,
    deckMode: state.deckMode,
    reasoning: state.reasoning,
    tuning: state.tuning,
    experiment: runIsExperiment(state),
    setSettings: state.setSettings,
    setTuning: state.setTuning,
    resetTuning: state.resetTuning,
  })));

  return (
    <Section title="Parameters">
      <label className="flex items-center justify-between py-1 text-sm">
        Temperature
        <NumberInput min={0} max={2} step={0.1} value={s.temperature}
          onChange={(e) => s.setSettings({ temperature: Number(e.target.value) })} />
      </label>
      <Checkbox checked={s.deckMode}
        onChange={(e) => s.setSettings({ deckMode: e.target.checked })}>
        deck mode
      </Checkbox>
      <Checkbox checked={s.reasoning}
        onChange={(e) => s.setSettings({ reasoning: e.target.checked })}>
        allow reasoning
      </Checkbox>

      <details className="mt-2">
        <summary className="cursor-pointer text-xs text-ink-dim">
          Algorithm {s.experiment ? <Badge tone="warn">experiment</Badge> : null}
        </summary>
        <Muted className="my-1.5">
          The composer's gates and the lint's caps. Change one and every cell is
          badged “not the app’s algorithm” — the comparison stays honest, and
          conformance still tests the shipping values.
        </Muted>
        {([
          ["topAppFloor", "top app floor"],
          ["clockPeakFloor", "clock peak floor"],
          ["evidenceFloor", "evidence floor"],
          ["essayMaxWords", "essay max words"],
          ["captionMaxWords", "caption max words"],
        ] as const).map(([key, label]) => (
          <label key={key} className="flex items-center justify-between py-1 text-xs">
            {label}
            <NumberInput
              value={s.tuning[key]}
              aria-label={label}
              onChange={(e) => s.setTuning({ [key]: Number(e.target.value) })}
            />
          </label>
        ))}
        {s.experiment ? (
          <Button variant="ghost" size="sm" onClick={s.resetTuning}>
            Back to the app’s values
          </Button>
        ) : null}
      </details>

      <Muted className="mt-2">
        Routing is fixed at <code>zdr</code> + <code>data_collection: deny</code>,
        exactly as the app sends it. Not a setting, and not tunable above.
      </Muted>
    </Section>
  );
}

function RunPanel() {
  const s = useBench(useShallow((state) => ({
    running: state.running,
    budget: state.budget,
    concurrency: state.concurrency,
    autoRefill: state.autoRefill,
    hideLabels: state.hideLabels,
    runStatus: state.runStatus,
    apiKey: state.apiKey,
    setSettings: state.setSettings,
    setUI: state.setUI,
    clearCells: state.clearCells,
  })));
  // estimateRound renders the document for every selected week, so it is
  // memoised on the inputs that actually change it rather than run on every
  // store write.
  const estimateInputs = useBench(useShallow((state) => ({
    activeIds: state.activeIds,
    selectedModels: state.selectedModels,
    deckMode: state.deckMode,
    reasoning: state.reasoning,
    models: state.models,
    tuning: state.tuning,
    datasets: state.datasets,
  })));
  const estimate = useMemo(
    () => estimateRound(useBench.getState()).text,
    [estimateInputs],
  );
  const blocked = !keyIsUsable(s.apiKey.length > 0);

  return (
    <Section title="Run">
      <label className="flex items-center justify-between py-1 text-sm">
        Concurrency
        <NumberInput min={1} max={16} step={1} value={s.concurrency}
          onChange={(e) => s.setSettings({ concurrency: Number(e.target.value) })} />
      </label>
      <label className="flex items-center justify-between py-1 text-sm">
        Budget (USD)
        <NumberInput min={0.01} step={0.25} value={s.budget}
          onChange={(e) => s.setSettings({ budget: Number(e.target.value) })} />
      </label>
      <Checkbox checked={s.autoRefill}
        onChange={(e) => s.setSettings({ autoRefill: e.target.checked })}>
        auto-refill on scroll
      </Checkbox>
      <Checkbox checked={s.hideLabels}
        onChange={(e) => s.setUI({ hideLabels: e.target.checked })}>
        hide model labels
      </Checkbox>

      <div className="flex flex-wrap gap-2">
        <Button variant="primary" disabled={s.running || blocked}
          onClick={() => void runRound()}>Run</Button>
        <Button variant="ghost" disabled={!s.running} onClick={abortRun}>Stop</Button>
      </div>
      <Muted>{s.runStatus || estimate}</Muted>

      <div className="mt-1.5 flex flex-wrap gap-2">
        <Button variant="ghost" onClick={exportRun}>Export run</Button>
        <Button variant="ghost" onClick={s.clearCells}
          title="Clears the cards, not the spend counter — that money is already gone">
          Clear feed
        </Button>
      </div>
    </Section>
  );
}

function exportRun() {
  const s = useBench.getState();
  downloadText(
    `review-bench-${s.runId ?? "run"}.json`,
    JSON.stringify({
      exportedAt: new Date().toISOString(),
      promptVersion: s.promptVersion,
      prompt: currentPrompt(s),
      tuning: s.tuning,
      experiment: runIsExperiment(s),
      spentUSD: s.spent,
      cells: s.cells,
    }, null, 2),
  );
}

export function Rail() {
  return (
    <aside className="h-full w-[300px] shrink-0 overflow-y-auto border-r border-line p-3.5">
      <KeyPanel />
      <ModelSlate />
      <PromptPanel />
      <ParametersPanel />
      <RunPanel />
      {IS_DEV_SERVER ? (
        <Muted className="border-t border-line pt-2">
          dev server · {OFFLINE ? "offline stand-in" : "OpenRouter"}
        </Muted>
      ) : null}
    </aside>
  );
}
