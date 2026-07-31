// The bench's state (0058).
//
// Six slices in one Zustand store. Components read through narrow selectors;
// the run queue writes through actions from outside React entirely.
//
// What is NOT in here: the AbortController, in-flight promises, and the run
// history. The first two are the queue's own business and would break `persist`
// if they were state; the third lives in IndexedDB because a sixty-cell run
// with full decks is megabytes and localStorage caps out around five.

import { create } from "zustand";
import { persist } from "zustand/middleware";

import type {
  CatalogModel, Cell, Dataset, Tuning, WeeklyDigest,
} from "../core/types.ts";
import { APP_TUNING, isExperiment } from "../core/types.ts";
import { digestFromRows } from "../core/digest.ts";

export type View = "feed" | "matrix" | "stack";
export type GroupBy = "dataset" | "model" | "prompt" | "flat";
export type BodyMode = "deck" | "prose" | "raw";

export interface BenchState {
  // --- key -----------------------------------------------------------------
  apiKey: string;
  sessionOnly: boolean;
  setKey: (apiKey: string, sessionOnly?: boolean) => void;

  // --- catalog -------------------------------------------------------------
  models: CatalogModel[];
  catalogError: string | null;
  catalogLoading: boolean;
  modelSearch: string;
  structuredOnly: boolean;
  selectedModels: string[];
  slates: Record<string, string[]>;
  setModels: (models: CatalogModel[]) => void;
  setCatalogError: (error: string | null) => void;
  setCatalogLoading: (loading: boolean) => void;
  setModelSearch: (search: string) => void;
  setStructuredOnly: (only: boolean) => void;
  toggleModel: (id: string) => void;
  setSelectedModels: (ids: string[]) => void;
  saveSlate: (name: string) => void;

  // --- datasets ------------------------------------------------------------
  datasets: Record<string, Dataset>;
  activeIds: string[];
  primaryId: string | null;
  upsertDataset: (dataset: Dataset) => void;
  removeDataset: (id: string) => void;
  toggleDataset: (id: string) => void;
  setPrimary: (id: string) => void;

  // --- prompts -------------------------------------------------------------
  promptsOnDisk: Record<string, string>;
  promptDrafts: Record<string, string>;
  promptVersion: string;
  setPromptsOnDisk: (prompts: Record<string, string>) => void;
  setPromptVersion: (version: string) => void;
  setPromptDraft: (version: string, text: string) => void;
  revertPrompt: (version: string) => void;

  // --- run -----------------------------------------------------------------
  cells: Cell[];
  runId: string | null;
  running: boolean;
  spent: number;
  round: number;
  budget: number;
  concurrency: number;
  autoRefill: boolean;
  temperature: number;
  deckMode: boolean;
  reasoning: boolean;
  tuning: Tuning;
  runStatus: string;
  appendCells: (cells: Cell[]) => void;
  updateCell: (id: string, patch: Partial<Cell>) => void;
  clearCells: () => void;
  spend: (usd: number) => void;
  setRun: (patch: Partial<Pick<BenchState,
    "runId" | "running" | "round" | "runStatus" | "spent">>) => void;
  setSettings: (patch: Partial<Pick<BenchState,
    "budget" | "concurrency" | "autoRefill" | "temperature" | "deckMode"
    | "reasoning">>) => void;
  setTuning: (patch: Partial<Tuning>) => void;
  resetTuning: () => void;

  // --- ui ------------------------------------------------------------------
  view: View;
  groupBy: GroupBy;
  bodyMode: BodyMode;
  hideLabels: boolean;
  sentinelVisible: boolean;
  baselineRunId: string | null;
  setUI: (patch: Partial<Pick<BenchState,
    "view" | "groupBy" | "bodyMode" | "hideLabels" | "sentinelVisible"
    | "baselineRunId">>) => void;
}

export const useBench = create<BenchState>()(persist((set, get) => ({
  // --- key ---
  apiKey: "",
  sessionOnly: false,
  setKey: (apiKey, sessionOnly) => set((s) => ({
    apiKey,
    sessionOnly: sessionOnly ?? s.sessionOnly,
  })),

  // --- catalog ---
  models: [],
  catalogError: null,
  catalogLoading: false,
  modelSearch: "",
  structuredOnly: true,
  selectedModels: [],
  slates: {},
  setModels: (models) => set({ models, catalogError: null }),
  setCatalogError: (catalogError) => set({ catalogError }),
  setCatalogLoading: (catalogLoading) => set({ catalogLoading }),
  setModelSearch: (modelSearch) => set({ modelSearch }),
  setStructuredOnly: (structuredOnly) => set({ structuredOnly }),
  toggleModel: (id) => set((s) => ({
    selectedModels: s.selectedModels.includes(id)
      ? s.selectedModels.filter((m) => m !== id)
      : [...s.selectedModels, id],
  })),
  setSelectedModels: (selectedModels) => set({ selectedModels }),
  saveSlate: (name) => set((s) => ({
    slates: { ...s.slates, [name]: [...s.selectedModels] },
  })),

  // --- datasets ---
  datasets: {},
  activeIds: [],
  primaryId: null,
  upsertDataset: (dataset) => set((s) => ({
    datasets: { ...s.datasets, [dataset.id]: dataset },
  })),
  removeDataset: (id) => set((s) => {
    const datasets = { ...s.datasets };
    delete datasets[id];
    const activeIds = s.activeIds.filter((a) => a !== id);
    return {
      datasets,
      activeIds,
      primaryId: s.primaryId === id ? (activeIds[0] ?? null) : s.primaryId,
    };
  }),
  toggleDataset: (id) => set((s) => {
    // Never end up with nothing selected: the preview and the estimate both
    // need a primary week, and an empty state here reads as a bug.
    if (s.activeIds.includes(id) && s.activeIds.length > 1) {
      const activeIds = s.activeIds.filter((a) => a !== id);
      return {
        activeIds,
        primaryId: s.primaryId === id ? (activeIds[0] ?? null) : s.primaryId,
      };
    }
    return { activeIds: [...new Set([...s.activeIds, id])], primaryId: id };
  }),
  setPrimary: (primaryId) => set({ primaryId }),

  // --- prompts ---
  promptsOnDisk: {},
  promptDrafts: {},
  promptVersion: "",
  setPromptsOnDisk: (promptsOnDisk) => set({ promptsOnDisk }),
  setPromptVersion: (promptVersion) => set({ promptVersion }),
  setPromptDraft: (version, text) => set((s) => ({
    promptDrafts: { ...s.promptDrafts, [version]: text },
  })),
  revertPrompt: (version) => set((s) => {
    const promptDrafts = { ...s.promptDrafts };
    delete promptDrafts[version];
    return { promptDrafts };
  }),

  // --- run ---
  cells: [],
  runId: null,
  running: false,
  spent: 0,
  round: 0,
  budget: 2,
  concurrency: 6,
  autoRefill: false,
  temperature: 0.6,
  deckMode: true,
  reasoning: true,
  tuning: { ...APP_TUNING },
  runStatus: "",
  appendCells: (cells) => set((s) => ({ cells: [...s.cells, ...cells] })),
  updateCell: (id, patch) => set((s) => ({
    cells: s.cells.map((c) => (c.id === id ? { ...c, ...patch } : c)),
  })),
  clearCells: () => set({ cells: [], round: 0 }),
  spend: (usd) => set((s) => ({ spent: s.spent + usd })),
  setRun: (patch) => set(patch),
  setSettings: (patch) => set(patch),
  setTuning: (patch) => set((s) => ({ tuning: { ...s.tuning, ...patch } })),
  resetTuning: () => set({ tuning: { ...APP_TUNING } }),

  // --- ui ---
  view: "feed",
  groupBy: "dataset",
  bodyMode: "deck",
  hideLabels: false,
  sentinelVisible: false,
  baselineRunId: null,
  setUI: (patch) => set(patch),
}), {
  name: "am-bench",
  version: 1,
  /**
   * What survives a reload. Deliberately narrow:
   *
   * - the key only when it is NOT session-only, which is the whole point of
   *   that switch;
   * - saved datasets but not fixtures, which are re-read from the repo;
   * - never `cells` (IndexedDB owns run history), never `models` (refetched),
   *   never `running`/`spent`, which describe a run that is already over.
   */
  partialize: (s) => ({
    apiKey: s.sessionOnly ? "" : s.apiKey,
    sessionOnly: s.sessionOnly,
    selectedModels: s.selectedModels,
    slates: s.slates,
    structuredOnly: s.structuredOnly,
    datasets: Object.fromEntries(
      Object.entries(s.datasets).filter(([, d]) => d.kind === "saved")),
    activeIds: s.activeIds,
    primaryId: s.primaryId,
    promptDrafts: s.promptDrafts,
    promptVersion: s.promptVersion,
    budget: s.budget,
    concurrency: s.concurrency,
    autoRefill: s.autoRefill,
    temperature: s.temperature,
    deckMode: s.deckMode,
    reasoning: s.reasoning,
    tuning: s.tuning,
    view: s.view,
    groupBy: s.groupBy,
    bodyMode: s.bodyMode,
    hideLabels: s.hideLabels,
  }),
  /**
   * A persisted blob was written by an older version of this page, so it is not
   * trustworthy. Merge field by field and drop anything shaped wrong rather
   * than letting a stale value crash the boot.
   */
  merge: (persisted, current) => {
    const saved = (persisted ?? {}) as Partial<BenchState>;
    const tuning = saved.tuning && typeof saved.tuning === "object"
      ? { ...APP_TUNING, ...saved.tuning }
      : { ...APP_TUNING };
    return { ...current, ...saved, tuning };
  },
}));

/**
 * The session-only key never touches localStorage, but it still has to survive
 * a reload within the tab. sessionStorage is the right home, and keeping it out
 * of `persist` means there is exactly one place the key is written.
 */
const SESSION_KEY = "am-bench:sessionKey";

export function loadSessionKey(): void {
  const key = sessionStorage.getItem(SESSION_KEY);
  if (key) useBench.setState({ apiKey: key, sessionOnly: true });
}

useBench.subscribe((state, previous) => {
  if (state.apiKey === previous.apiKey && state.sessionOnly === previous.sessionOnly) {
    return;
  }
  if (state.sessionOnly && state.apiKey) {
    sessionStorage.setItem(SESSION_KEY, state.apiKey);
  } else {
    sessionStorage.removeItem(SESSION_KEY);
  }
});

// MARK: - Derived reads
//
// The digest is DERIVED from a dataset's rows, never stored. Recomputing it is
// cheap for a normal week and not free for a 4,000-reach one, so it is memoised
// on the rows array's identity — which only changes when the studio edits it.

const digestCache = new WeakMap<Dataset["rows"], WeeklyDigest>();

export function digestOf(dataset: Dataset): WeeklyDigest {
  const cached = digestCache.get(dataset.rows);
  if (cached) return cached;
  const digest = digestFromRows(dataset.rows, {
    weekEnding: dataset.weekEnding,
    firstWeek: dataset.firstWeek,
    lastHeadline: dataset.lastHeadline,
    priorCounts: dataset.priorCounts,
  });
  digestCache.set(dataset.rows, digest);
  return digest;
}

export function primaryDataset(s: BenchState): Dataset | null {
  return s.primaryId ? (s.datasets[s.primaryId] ?? null) : null;
}

export function activeDatasets(s: BenchState): Dataset[] {
  return s.activeIds
    .map((id) => s.datasets[id])
    .filter((d): d is Dataset => Boolean(d));
}

export function currentPrompt(s: BenchState): string {
  return s.promptDrafts[s.promptVersion] ?? s.promptsOnDisk[s.promptVersion] ?? "";
}

export function promptIsEdited(s: BenchState): boolean {
  const draft = s.promptDrafts[s.promptVersion];
  return draft !== undefined && draft !== s.promptsOnDisk[s.promptVersion];
}

export function runIsExperiment(s: BenchState): boolean {
  return isExperiment(s.tuning);
}
