// The Review Bench (0057): wiring, the run queue, and the three views.
//
// Served from the REPO ROOT, so the prompts and fixtures below are the real
// files on disk, not copies. That is the point of the whole arrangement: edit
// AttentionMirror/Review/Prompts/review-prompt-v11.txt in your editor, reload
// this page, run. No build, no rebuild, no simulator.

import { renderDocument } from "./document.js";
import { manifestFor, archetypeFor } from "./composer.js";
import {
  meetsEvidenceFloor, totalReaches, EVIDENCE_FLOOR,
  rowsFromDigest as rowsOf, priorCountsFromDigest as priorsOf,
} from "./digest.js";
import { generate, fetchModels, OpenRouterError, requestBody } from "./openrouter.js";
import { checkDeck, buildDeck, missingSlots } from "./lint.js";
import { el, renderCell, renderMatrixCell, renderDeck } from "./cards.js";
import { openStudio, wireStudio, digestOf } from "./studio.js";
import * as store from "./store.js";

const $ = (id) => document.getElementById(id);

/**
 * `?fake=1` points every request at lab/serve.mjs's offline stand-in instead of
 * OpenRouter. Same-origin, so the CSP allows it; no key leaves the page.
 *
 * The same idea as OpenRouterClient's DEBUG-only `-openRouterBaseURL` (0056):
 * the behaviours most worth testing — the ladder, the budget cap, the
 * incomplete-deck verdict, 429 backoff — are the ones a real provider will not
 * produce on demand. Release-grade code is not steerable this way; a local
 * bench is a different risk.
 */
const FAKE = new URLSearchParams(location.search).get("fake") === "1";
const API_BASE = FAKE ? `${location.origin}/__fake/v1` : "https://openrouter.ai/api/v1";

/** DigestFixtures.families, mirrored. A list of eighteen strings that moves
 *  about once a quarter; a generated manifest would be more machinery than it
 *  saves, and conformance.mjs reads the directory itself so a fixture added
 *  here-but-not-there fails loudly rather than silently. */
const FIXTURE_NAMES = [
  "freeform-week", "freeform-terse-week", "freeform-essay-week",
  "freeform-scattered-week",
  "saga-week-1", "saga-week-2", "saga-week-3", "saga-week-4",
  "heavy-week", "light-week", "big-change", "steady-week", "steady-week-2",
  "first-week", "thin-week", "short-answers-week",
  "absurd-week", "hostile-labels",
];

const state = {
  models: [],
  selectedModels: new Set(store.loadJSON("slate", [])),
  slates: store.loadJSON("slates", {}),
  prompts: new Map(),          // version -> text on disk
  promptVersion: null,
  datasets: new Map(),         // id -> {id, name, kind, rows|digest, ...}
  activeDatasets: new Set(),
  primaryDataset: null,
  cells: [],
  runId: null,
  running: false,
  aborter: null,
  spent: 0,
  round: 0,
  view: "feed",
  groupBy: "dataset",
  sentinelVisible: false,
  bodyMode: "deck",
  settings: store.loadJSON("settings", {
    temperature: 0.6, deckMode: true, reasoning: true,
    concurrency: 6, budget: 2, autoRefill: false, hideLabels: false,
    structuredOnly: true,
  }),
};

// MARK: - Boot

boot().catch((error) => {
  $("run-status").textContent = `boot failed: ${error.message}`;
  console.error(error);
});

async function boot() {
  if (FAKE) {
    $("fidelity-note").textContent =
      "OFFLINE: talking to lab/serve.mjs's stand-in, not OpenRouter";
    // The offline harness needs to see inside; the real bench exposes nothing.
    window.__bench = { state, runMore, maybeRefill };
  }
  wireStudio();
  wireRail();
  wireViews();
  wireInfiniteScroll();

  applySettings();
  $("key-input").value = store.loadKey();
  $("key-session").checked = store.keyIsSessionOnly();

  await Promise.all([loadPrompts(), loadFixtures()]);
  loadSavedDatasets();
  renderChips();
  renderSlates();
  refreshPreview();

  if ($("key-input").value || FAKE) refreshCatalog();
  else $("model-count").textContent = "(enter a key)";
}

// MARK: - Prompts

/**
 * Probe for prompt versions rather than keeping a list. Three consecutive
 * misses ends it, so adding review-prompt-v11.txt makes it appear on reload
 * with no code change anywhere — which is the fastest part of the loop.
 */
async function loadPrompts() {
  let misses = 0;
  for (let n = 1; n <= 40 && misses < 3; n++) {
    const path = `/AttentionMirror/Review/Prompts/review-prompt-v${n}.txt`;
    try {
      const response = await fetch(path);
      if (!response.ok) throw new Error(String(response.status));
      state.prompts.set(`v${n}`, await response.text());
      misses = 0;
    } catch {
      misses += 1;
    }
  }

  const select = $("prompt-select");
  select.replaceChildren();
  for (const version of state.prompts.keys()) {
    select.append(el("option", { value: version, text: version }));
  }
  const drafts = store.loadJSON("promptDrafts", {});
  const preferred = store.loadJSON("promptVersion", null);
  state.promptVersion = state.prompts.has(preferred)
    ? preferred
    : [...state.prompts.keys()].pop() ?? null;
  select.value = state.promptVersion ?? "";
  $("prompt-text").value = drafts[state.promptVersion]
    ?? state.prompts.get(state.promptVersion) ?? "";
  updatePromptStatus();
}

function updatePromptStatus() {
  const onDisk = state.prompts.get(state.promptVersion) ?? "";
  const edited = $("prompt-text").value !== onDisk;
  $("prompt-status").textContent = edited
    ? `${state.promptVersion} edited in the browser — save it to the repo before it counts as a version`
    : `${state.promptVersion} as on disk`;
}

// MARK: - Datasets

async function loadFixtures() {
  const results = await Promise.all(FIXTURE_NAMES.map(async (name) => {
    try {
      const response = await fetch(`/AttentionMirror/Review/Fixtures/${name}.json`);
      if (!response.ok) return null;
      return { name, digest: await response.json() };
    } catch {
      return null;
    }
  }));

  for (const result of results) {
    if (!result) continue;
    state.datasets.set(result.name, {
      id: result.name,
      name: result.name,
      kind: "fixture",
      digest: result.digest,
    });
  }
  const first = state.datasets.keys().next().value;
  if (first) {
    state.activeDatasets.add(first);
    state.primaryDataset = first;
  }
}

function loadSavedDatasets() {
  for (const dataset of store.loadDatasets()) {
    state.datasets.set(dataset.id, { ...dataset, kind: "saved" });
  }
}

/** Every dataset resolves to a digest the same way: derived, never stored. */
function digestFor(dataset) {
  return dataset.kind === "fixture" ? dataset.digest : digestOf(dataset);
}

function renderChips() {
  const chips = $("dataset-chips");
  chips.replaceChildren();
  for (const dataset of state.datasets.values()) {
    const chip = el("button", {
      type: "button",
      class: `chip${state.activeDatasets.has(dataset.id) ? " on" : ""}` +
             `${dataset.kind === "saved" ? " saved" : ""}`,
      text: dataset.name,
      title: dataset.kind === "saved"
        ? "saved locally — click to select, double-click to edit"
        : "repo fixture — double-click to fork into an editable copy",
      onclick: () => {
        if (state.activeDatasets.has(dataset.id) && state.activeDatasets.size > 1) {
          state.activeDatasets.delete(dataset.id);
        } else {
          state.activeDatasets.add(dataset.id);
          state.primaryDataset = dataset.id;
        }
        renderChips();
        refreshPreview();
      },
      ondblclick: () => forkIntoStudio(dataset),
    });
    chips.append(chip);
  }
}

function forkIntoStudio(dataset) {
  const digest = digestFor(dataset);
  const editable = dataset.kind === "saved" ? dataset : {
    id: `ds-${Date.now().toString(36)}`,
    name: `${dataset.name} (fork)`,
    rows: rowsOf(digest),
    weekEnding: digest.weekEnding,
    firstWeek: Boolean(digest.firstWeek),
    lastHeadline: digest.lastHeadline ?? null,
    priorCounts: priorsOf(digest),
  };
  openStudio(editable, (saved) => {
    if (saved) {
      state.datasets.set(saved.id, { ...saved, kind: "saved" });
      state.activeDatasets.add(saved.id);
      state.primaryDataset = saved.id;
    } else {
      state.datasets.delete(editable.id);
      state.activeDatasets.delete(editable.id);
    }
    renderChips();
    refreshPreview();
  });
}

// MARK: - The document preview

function refreshPreview() {
  const dataset = state.datasets.get(state.primaryDataset);
  if (!dataset) return;
  const digest = digestFor(dataset);
  const manifest = state.settings.deckMode ? manifestFor(digest) : null;
  const document_ = renderDocument(digest, manifest);

  $("preview-doc").textContent = document_;
  const rows = (digest.reachLog ?? []).length;
  $("preview-stats").textContent =
    `${dataset.name} · ${rows} log rows · ~${Math.round(document_.length / 4)} tokens` +
    (rows > 250 ? ` · ${rows - 250} rows truncated by maxLogRows` : "");

  const note = $("floor-note");
  if (!meetsEvidenceFloor(digest)) {
    note.textContent =
      `${dataset.name} is below the evidence floor: ${totalReaches(digest)} reaches ` +
      `< ${EVIDENCE_FLOOR}. The app would say nothing at all for this week, so the ` +
      `bench will not generate it either. That is the correct behaviour, not a bug.`;
    note.classList.remove("hidden");
  } else {
    note.classList.add("hidden");
  }
  updateEstimate();
}

// MARK: - The catalog

async function refreshCatalog() {
  const key = $("key-input").value.trim() || (FAKE ? "offline" : "");
  if (!key) return;
  $("model-count").textContent = "(loading…)";
  try {
    state.models = await fetchModels(key, API_BASE);
    renderModels();
  } catch (error) {
    $("model-count").textContent = "";
    $("key-status").textContent = `catalog failed: ${error.detail ?? error.message}`;
  }
}

function renderModels() {
  const search = $("model-search").value.trim().toLowerCase();
  const list = $("model-list");
  list.replaceChildren();

  const visible = state.models
    .filter((m) => !state.settings.structuredOnly || m.supportsStructuredOutputs)
    .filter((m) => !search || m.id.toLowerCase().includes(search) ||
                   m.name.toLowerCase().includes(search))
    .sort((a, b) => a.completionPricePerToken - b.completionPricePerToken);

  // Selected models that the live catalog no longer has: an id that retired
  // would otherwise fail at run time with a 400 nobody expected.
  const known = new Set(state.models.map((m) => m.id));
  for (const id of state.selectedModels) {
    if (known.has(id)) continue;
    list.append(el("label", { class: "model-row missing", title: "not in the live catalog" }, [
      el("input", {
        type: "checkbox", checked: true,
        onchange: () => { state.selectedModels.delete(id); persistSlate(); renderModels(); },
      }),
      el("span", { class: "id", text: id }),
      el("span", { class: "price", text: "retired" }),
    ]));
  }

  for (const model of visible.slice(0, 400)) {
    list.append(el("label", { class: "model-row", title: model.name }, [
      el("input", {
        type: "checkbox",
        checked: state.selectedModels.has(model.id),
        onchange: (event) => {
          if (event.target.checked) state.selectedModels.add(model.id);
          else state.selectedModels.delete(model.id);
          persistSlate();
          updateEstimate();
        },
      }),
      el("span", { class: "id", text: model.id }),
      el("span", {
        class: "price",
        text: `$${(model.completionPricePerToken * 1e6).toFixed(2)}/M` +
              (model.contextLength ? ` · ${Math.round(model.contextLength / 1000)}k` : ""),
        title: "completion price per million tokens · context length",
      }),
    ]));
  }
  $("model-count").textContent = `${state.selectedModels.size} of ${visible.length}`;
  updateEstimate();
}

function persistSlate() {
  store.saveJSON("slate", [...state.selectedModels]);
  $("model-count").textContent = `${state.selectedModels.size} selected`;
}

function renderSlates() {
  const select = $("slate-select");
  select.replaceChildren(el("option", { value: "", text: "slates…" }));
  for (const name of Object.keys(state.slates)) {
    select.append(el("option", { value: name, text: name }));
  }
}

// MARK: - Cost

/**
 * A pre-run estimate, deliberately pessimistic on the output side: OpenRouter
 * derives the thinking budget from max_tokens, so a medium-effort run can bill
 * thousands of tokens you never see in the answer.
 */
function updateEstimate() {
  const dataset = state.datasets.get(state.primaryDataset);
  if (!dataset) return;
  const digest = digestFor(dataset);
  const document_ = renderDocument(digest, state.settings.deckMode ? manifestFor(digest) : null);
  const inputTokens = (document_.length + $("prompt-text").value.length) / 4;
  const outputTokens = state.settings.deckMode ? 2400 : 900;
  const thinking = state.settings.reasoning ? 2000 : 0;

  let estimate = 0;
  for (const id of state.selectedModels) {
    const model = state.models.find((m) => m.id === id);
    if (!model) continue;
    estimate += inputTokens * model.promptPricePerToken
             + (outputTokens + thinking) * model.completionPricePerToken;
  }
  // Weeks below the evidence floor never run, so they must not be estimated
  // either — an estimate that counts a week the bench will refuse to generate
  // is the same lie the template floor used to tell about failed generations.
  const runnable = [...state.activeDatasets].filter((id) => {
    const d = state.datasets.get(id);
    return d && meetsEvidenceFloor(digestFor(d));
  }).length;
  const skipped = state.activeDatasets.size - runnable;
  const cells = state.selectedModels.size * runnable;
  $("run-status").textContent = cells === 0
    ? (state.selectedModels.size === 0
        ? "select at least one model"
        : "every selected week is below the evidence floor")
    : `${cells} cell${cells > 1 ? "s" : ""} · about ` +
      `$${(estimate * runnable).toFixed(4)} per round (pessimistic)` +
      (skipped ? ` · ${skipped} week${skipped > 1 ? "s" : ""} below the floor, skipped` : "");
}

function renderSpend() {
  $("spend").textContent = `$${state.spent.toFixed(4)}`;
  $("spend-cap").textContent = `of $${Number(state.settings.budget).toFixed(2)}`;
}

// MARK: - The run

function buildCells() {
  const cells = [];
  state.round += 1;
  for (const datasetId of state.activeDatasets) {
    const dataset = state.datasets.get(datasetId);
    if (!dataset) continue;
    const digest = digestFor(dataset);
    if (!meetsEvidenceFloor(digest)) continue;   // the app would say nothing

    const manifest = state.settings.deckMode ? manifestFor(digest) : null;
    const document_ = renderDocument(digest, manifest);
    for (const modelId of state.selectedModels) {
      cells.push({
        id: `${state.runId}-${cells.length}-${state.round}`,
        runId: state.runId,
        datasetId,
        datasetName: dataset.name,
        modelId,
        promptVersion: state.promptVersion,
        temperature: Number(state.settings.temperature),
        round: state.round,
        status: "queued",
        digest,
        manifest,
        document: document_,
      });
    }
  }
  return cells;
}

async function runMore() {
  if (state.running) return;
  const key = $("key-input").value.trim() || (FAKE ? "offline" : "");
  if (!key) {
    $("run-status").textContent = "no key: paste one, or use the page offline for previews";
    return;
  }
  const budget = Number(state.settings.budget);
  if (!Number.isFinite(budget) || budget <= 0) {
    $("run-status").textContent =
      "set a budget first — the cap is required, because a slate that keeps " +
      "refilling is a slate that keeps spending";
    $("budget").focus();
    return;
  }
  if (state.spent >= budget) {
    $("run-status").textContent = "budget cap reached — raise it to keep going";
    return;
  }

  state.runId ??= `run-${Date.now().toString(36)}`;
  const fresh = buildCells();
  if (fresh.length === 0) {
    $("run-status").textContent =
      "nothing to run (no models selected, or every selected week is below the floor)";
    return;
  }

  state.cells.push(...fresh);
  renderFeed();

  state.running = true;
  state.aborter = new AbortController();   // a fresh one: Stop aborts the old
  $("run").disabled = true;
  $("stop").disabled = false;

  await store.putRun({
    id: state.runId, startedAt: Date.now(),
    promptVersion: state.promptVersion, budget: state.settings.budget,
  });

  const queue = fresh[Symbol.iterator]();
  const workers = Array.from(
    { length: Math.max(1, Number(state.settings.concurrency)) },
    () => worker(queue, key));
  await Promise.all(workers);

  state.running = false;
  $("run").disabled = false;
  $("stop").disabled = true;
  if (state.spent >= Number(state.settings.budget)) {
    $("run-status").textContent =
      `stopped at the budget cap ($${state.spent.toFixed(4)}). Raise it to continue.`;
  } else {
    updateEstimate();
    maybeRefill();
  }
}

async function worker(queue, key) {
  for (const cell of queue) {
    if (state.aborter.signal.aborted) return;
    if (state.spent >= Number(state.settings.budget)) {
      cell.status = "failed";
      cell.error = "skipped: budget cap reached";
      updateCell(cell);
      continue;
    }

    cell.status = "inflight";
    updateCell(cell);

    const model = state.models.find((m) => m.id === cell.modelId)
      ?? { id: cell.modelId, promptPricePerToken: 0, completionPricePerToken: 0 };

    try {
      const result = await withRetries(() => generate({
        apiKey: key,
        model,
        system: $("prompt-text").value,
        document: cell.document,
        deck: Boolean(cell.manifest),
        temperature: cell.temperature,
        allowReasoning: state.settings.reasoning,
        signal: state.aborter.signal,
        base: API_BASE,
        onRelax: (rung) => { cell.relaxedTo = rung; updateCell(cell); },
      }), cell);

      Object.assign(cell, {
        review: result.review,
        promptTokens: result.promptTokens,
        completionTokens: result.completionTokens,
        reasoningTokens: result.reasoningTokens,
        costUSD: result.costUSD,
        costWasReported: result.costWasReported,
        latencyMs: result.latencyMs,
      });

      if (cell.manifest) {
        cell.deck = buildDeck(cell.digest, result.review, cell.manifest,
                              archetypeFor(cell.digest));
        cell.missing = missingSlots(result.review, cell.manifest);
        cell.lint = checkDeck(result.review, cell.digest, cell.manifest);
        // A deck that failed to build still has copy worth looking at; show it
        // clearly marked rather than hiding the evidence of how it failed.
        if (!cell.deck) {
          cell.deckPreview = {
            weekEnding: cell.digest.weekEnding,
            manifest: cell.manifest.filter((entry) =>
              (result.review.cards ?? []).some((c) => c.kind === entry.kind)),
            copy: result.review.cards ?? [],
            archetype: result.review.archetype ?? archetypeFor(cell.digest),
          };
        }
      }
      cell.status = cell.manifest && !cell.deck ? "incomplete" : "complete";
      state.spent += result.costUSD;
      renderSpend();
    } catch (error) {
      if (error?.name === "AbortError") {
        cell.status = "failed";
        cell.error = "stopped";
      } else {
        cell.status = "failed";
        cell.error = error instanceof OpenRouterError
          ? `${error.kind}${error.status ? ` ${error.status}` : ""}: ${error.detail ?? ""}`
          : String(error?.message ?? error);
        if (error instanceof OpenRouterError && error.isFatal) {
          state.aborter.abort();
          $("run-status").textContent =
            `run stopped: ${error.detail ?? error.message}`;
        }
      }
    }

    updateCell(cell);
    store.putCell(serializable(cell)).catch(() => {});
  }
}

/** 429 is the one status worth waiting out; OpenRouter asks for backoff. */
async function withRetries(work, cell, attempts = 3) {
  for (let attempt = 0; ; attempt++) {
    try {
      return await work();
    } catch (error) {
      const is429 = error instanceof OpenRouterError
        && error.kind === "upstream" && error.status === 429;
      if (!is429 || attempt >= attempts - 1) throw error;
      // Retry-After when the provider sent one, exponential backoff when it
      // did not. Guessing over an explicit instruction is how a bench gets a
      // key rate-limited for the rest of the afternoon.
      const delay = error.retryAfterMs ?? 1000 * 2 ** attempt;
      cell.error = `rate limited, retrying in ${Math.round(delay / 1000)}s` +
                   (error.retryAfterMs ? " (Retry-After)" : "");
      updateCell(cell);
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
}

/** Cells carry a whole digest and manifest; history only needs the result. */
function serializable(cell) {
  const { digest, manifest, document: _doc, deckPreview, ...rest } = cell;
  return { ...rest, weekEnding: digest?.weekEnding };
}

// MARK: - Views

function updateCell(cell) {
  const existing = document.getElementById(`cell-${cell.id}`);
  if (!existing) return renderFeed();
  if (state.view !== "feed") return renderFeed();
  existing.replaceWith(renderCell(cell, {
    mode: state.bodyMode, onAction: cellAction,
  }));
}

function cellAction(action, cell) {
  if (action === "pin") cell.pinned = !cell.pinned;
  if (action === "keep") cell.kept = !cell.kept;
  if (action === "copy") {
    navigator.clipboard?.writeText(JSON.stringify({
      request: requestBody({
        model: cell.modelId, system: $("prompt-text").value,
        document: cell.document, deck: Boolean(cell.manifest),
        temperature: cell.temperature, allowReasoning: state.settings.reasoning,
      }),
      response: cell.review ?? null,
    }, null, 2));
  }
  if (action === "reroll") {
    const clone = {
      ...cell,
      id: `${cell.id}-r${Date.now().toString(36)}`,
      status: "queued", review: undefined, deck: undefined, lint: undefined,
      error: undefined, relaxedTo: undefined,
    };
    state.cells.push(clone);
    renderFeed();
    runOne(clone);
    return;
  }
  renderFeed();
}

async function runOne(cell) {
  const key = $("key-input").value.trim() || (FAKE ? "offline" : "");
  if (!key) return;
  const previouslyRunning = state.running;
  state.aborter ??= new AbortController();
  await worker([cell][Symbol.iterator](), key);
  state.running = previouslyRunning;
}

function renderFeed() {
  const feed = $("feed");
  feed.className = `feed ${state.view}`;
  feed.replaceChildren();

  if (state.view === "matrix") return renderMatrix(feed);
  if (state.view === "stack") return renderStack(feed);

  const ordered = [...state.cells].sort((a, b) =>
    Number(b.pinned ?? false) - Number(a.pinned ?? false));

  const groupBy = { dataset: "datasetName", model: "modelId",
                    prompt: "promptVersion", flat: null }[state.groupBy];
  if (groupBy) {
    ordered.sort((a, b) =>
      Number(b.pinned ?? false) - Number(a.pinned ?? false) ||
      String(a[groupBy]).localeCompare(String(b[groupBy])));
  }
  let lastGroup = null;
  for (const cell of ordered) {
    if (groupBy && cell[groupBy] !== lastGroup) {
      lastGroup = cell[groupBy];
      feed.append(el("div", { class: "group-heading", text: lastGroup }));
    }
    feed.append(renderCell(cell, { mode: state.bodyMode, onAction: cellAction }));
  }
}

function renderMatrix(feed) {
  const models = [...new Set(state.cells.map((c) => c.modelId))];
  const columns = [...new Set(state.cells.map((c) =>
    `${c.promptVersion} · t${c.temperature} · ${c.datasetName}`))];

  const table = el("table", { class: "matrix-table" });
  table.append(el("tr", {}, [
    el("th", { text: "model" }),
    ...columns.map((c) => el("th", { text: c })),
  ]));
  for (const model of models) {
    table.append(el("tr", {}, [
      el("th", { text: model }),
      ...columns.map((column) => el("td", {}, renderMatrixCell(
        state.cells.find((c) => c.modelId === model &&
          `${c.promptVersion} · t${c.temperature} · ${c.datasetName}` === column)))),
    ]));
  }
  feed.append(table);
}

/**
 * One card kind across every result at once. The fastest way to judge voice,
 * because the only variable left is the writer.
 */
function renderStack(feed) {
  const kinds = ["essay", "ownWords", "topApp", "clock", "archetype"];
  for (const kind of kinds) {
    const withKind = state.cells.filter((c) =>
      (c.review?.cards ?? []).some((card) => card.kind === kind));
    if (withKind.length === 0) continue;
    feed.append(el("div", { class: "group-heading", text: kind }));
    for (const cell of withKind) {
      const entry = cell.manifest.find((m) => m.kind === kind)
        ?? { kind, numbers: [] };
      const copy = cell.review.cards.find((c) => c.kind === kind);
      feed.append(el("div", { class: "cell" }, [
        el("div", { class: "cell-head" }, [
          el("span", { class: "model", text: cell.modelId }),
          el("span", { class: "meta", text: `${cell.promptVersion} · ${cell.datasetName}` }),
        ]),
        el("div", { class: "cell-body" }, [
          renderDeck({
            weekEnding: cell.digest.weekEnding,
            manifest: [entry],
            copy: [copy],
            archetype: cell.review.archetype ?? archetypeFor(cell.digest),
          }, cell.digest),
        ]),
      ]));
    }
  }
}

function wireViews() {
  $("group-by").addEventListener("change", (event) => {
    state.groupBy = event.target.value;
    renderFeed();
  });

  for (const button of document.querySelectorAll(".view-button")) {
    button.addEventListener("click", () => {
      state.view = button.dataset.view;
      for (const other of document.querySelectorAll(".view-button")) {
        other.classList.toggle("on", other === button);
      }
      renderFeed();
    });
  }
}

/**
 * Auto-refill: sitting at the bottom of the feed keeps enqueuing rounds of the
 * same slate, with fresh sampling. This is what "an infinite list of models
 * doing the same review" means once it has to be paid for — so it is off by
 * default, bounded by the budget cap, and stops the moment you scroll away or
 * press Stop.
 *
 * An IntersectionObserver alone is not enough: it fires on TRANSITIONS, and on
 * a short feed the sentinel never leaves the viewport, so the second round
 * would never come. The observer tracks visibility; maybeRefill re-checks after
 * every round.
 */
function wireInfiniteScroll() {
  const observer = new IntersectionObserver((entries) => {
    state.sentinelVisible = entries.some((e) => e.isIntersecting);
    maybeRefill();
  }, { rootMargin: "300px" });
  observer.observe($("sentinel"));
}

function updateSentinel() {
  const cap = state.spent >= Number(state.settings.budget);
  $("sentinel").textContent = cap
    ? "budget cap reached — raise it to keep going"
    : state.settings.autoRefill
      ? "auto-refill is on: stay here and the slate runs again"
      : state.cells.length
        ? "end of feed — turn on auto-refill to keep going"
        : "";
}

function maybeRefill() {
  updateSentinel();
  if (!state.settings.autoRefill || state.running) return;
  if (!state.sentinelVisible || state.cells.length === 0) return;
  if (state.aborter?.signal.aborted) return;
  if (state.spent >= Number(state.settings.budget)) return;
  // A beat between rounds, so Stop and the scroll away are always reachable.
  setTimeout(() => { if (!state.running) runMore(); }, 400);
}

// MARK: - The rail

function applySettings() {
  const s = state.settings;
  $("temperature").value = s.temperature;
  $("deck-mode").checked = s.deckMode;
  $("reasoning").checked = s.reasoning;
  $("concurrency").value = s.concurrency;
  $("budget").value = s.budget;
  $("auto-refill").checked = s.autoRefill;
  $("hide-labels").checked = s.hideLabels;
  $("model-structured").checked = s.structuredOnly;
  document.body.classList.toggle("anonymous", s.hideLabels);
  renderSpend();
  updateSentinel();
}

function bindSetting(id, key, read) {
  $(id).addEventListener("change", () => {
    state.settings[key] = read($(id));
    store.saveJSON("settings", state.settings);
    applySettings();
    refreshPreview();
    renderFeed();
  });
}

function wireRail() {
  $("key-input").addEventListener("change", () => {
    store.saveKey($("key-input").value.trim(), $("key-session").checked);
    refreshCatalog();
  });
  $("key-session").addEventListener("change", () => {
    store.saveKey($("key-input").value.trim(), $("key-session").checked);
  });

  $("model-search").addEventListener("input", renderModels);
  $("model-structured").addEventListener("change", (event) => {
    state.settings.structuredOnly = event.target.checked;
    store.saveJSON("settings", state.settings);
    renderModels();
  });

  $("slate-save").addEventListener("click", () => {
    const name = prompt("slate name");
    if (!name) return;
    state.slates[name] = [...state.selectedModels];
    store.saveJSON("slates", state.slates);
    renderSlates();
  });
  $("slate-select").addEventListener("change", (event) => {
    const slate = state.slates[event.target.value];
    if (!slate) return;
    state.selectedModels = new Set(slate);
    persistSlate();
    renderModels();
  });

  $("prompt-select").addEventListener("change", (event) => {
    state.promptVersion = event.target.value;
    store.saveJSON("promptVersion", state.promptVersion);
    const drafts = store.loadJSON("promptDrafts", {});
    $("prompt-text").value = drafts[state.promptVersion]
      ?? state.prompts.get(state.promptVersion) ?? "";
    updatePromptStatus();
    updateEstimate();
  });

  $("prompt-text").addEventListener("input", () => {
    const drafts = store.loadJSON("promptDrafts", {});
    drafts[state.promptVersion] = $("prompt-text").value;
    store.saveJSON("promptDrafts", drafts);
    updatePromptStatus();
    updateEstimate();
  });

  $("prompt-fork").addEventListener("click", () => {
    const versions = [...state.prompts.keys()].map((v) => Number(v.slice(1)));
    const next = `v${Math.max(0, ...versions) + 1}`;
    state.prompts.set(next, $("prompt-text").value);
    $("prompt-select").append(el("option", { value: next, text: next }));
    $("prompt-select").value = next;
    state.promptVersion = next;
    $("prompt-status").textContent =
      `${next} exists only in this browser until you save it to the repo`;
  });

  $("prompt-save").addEventListener("click", async () => {
    const path = `AttentionMirror/Review/Prompts/review-prompt-${state.promptVersion}.txt`;
    const result = await store.writeToRepo(path, $("prompt-text").value);
    if (result.ok) {
      state.prompts.set(state.promptVersion, $("prompt-text").value);
      $("prompt-status").textContent = `wrote ${path}`;
    } else {
      $("prompt-status").textContent =
        `could not write (${result.detail}). Serving with lab/serve.mjs enables this; ` +
        `otherwise use Download.`;
    }
  });

  $("prompt-download").addEventListener("click", () => {
    const blob = new Blob([$("prompt-text").value], { type: "text/plain" });
    const anchor = el("a", {
      href: URL.createObjectURL(blob),
      download: `review-prompt-${state.promptVersion}.txt`,
    });
    anchor.click();
  });

  $("prompt-revert").addEventListener("click", () => {
    $("prompt-text").value = state.prompts.get(state.promptVersion) ?? "";
    const drafts = store.loadJSON("promptDrafts", {});
    delete drafts[state.promptVersion];
    store.saveJSON("promptDrafts", drafts);
    updatePromptStatus();
  });

  bindSetting("temperature", "temperature", (n) => Number(n.value));
  bindSetting("deck-mode", "deckMode", (n) => n.checked);
  bindSetting("reasoning", "reasoning", (n) => n.checked);
  bindSetting("concurrency", "concurrency", (n) => Number(n.value));
  bindSetting("budget", "budget", (n) => Number(n.value));
  bindSetting("auto-refill", "autoRefill", (n) => n.checked);
  bindSetting("hide-labels", "hideLabels", (n) => n.checked);

  $("run").addEventListener("click", runMore);
  $("stop").addEventListener("click", () => {
    state.settings.autoRefill = false;
    $("auto-refill").checked = false;
    store.saveJSON("settings", state.settings);
    state.aborter?.abort();
    $("run-status").textContent = "stopping…";
  });

  $("new-dataset").addEventListener("click", () => {
    const dataset = state.datasets.get(state.primaryDataset);
    if (dataset) forkIntoStudio(dataset);
  });

  $("export-run").addEventListener("click", () => {
    store.downloadJSON(`review-bench-${state.runId ?? "run"}.json`, {
      exportedAt: new Date().toISOString(),
      promptVersion: state.promptVersion,
      prompt: $("prompt-text").value,
      settings: state.settings,
      spentUSD: state.spent,
      cells: state.cells.map(serializable),
    });
  });

  $("clear-feed").addEventListener("click", () => {
    state.cells = [];
    state.round = 0;
    renderFeed();
  });

  $("preview-doc").addEventListener("click", () => {
    navigator.clipboard?.writeText($("preview-doc").textContent);
  });
}
