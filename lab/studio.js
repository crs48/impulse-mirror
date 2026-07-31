// The dataset studio (0057).
//
// One rule runs through all three tabs: REACH ROWS ARE THE ONLY WRITABLE
// SURFACE. There is no input anywhere in here bound to a count, a comparison
// string, a histogram bucket, a peak hour, or an archetype — every one of those
// is computed from the rows on each keystroke and rendered read-only.
//
// This is not fussiness. scripts/regen-fixtures.py exists because the
// hand-authored fixtures had drifted into contradicting themselves (0055): a
// week claiming 119 reaches with a ten-row log. A week that disagrees with its
// own evidence tests nothing, because the model's job is to be grounded in it.

import {
  digestFromRows, rowsFromDigest, priorCountsFromDigest, parseLogRow,
  renderLogRow, sortRows, totalReaches, meetsEvidenceFloor, loggedAnswers,
  EVIDENCE_FLOOR,
} from "./digest.js";
import { manifestFor, archetypeFor, dominantHour } from "./composer.js";
import { generateDataset, DEFAULT_SPEC, HOUR_SHAPES, ANSWER_STYLES } from "./generate.js";
import { el } from "./cards.js";
import * as store from "./store.js";

const $ = (id) => document.getElementById(id);

/** The dataset currently open in the studio. */
let draft = null;
let onSaved = () => {};

export function openStudio(dataset, saved) {
  onSaved = saved ?? (() => {});
  draft = dataset ? structuredClone(dataset) : blankDataset();
  fillSpecControls(draft.spec ?? DEFAULT_SPEC);
  $("studio-name").value = draft.name ?? "";
  $("rows-text").value = draft.rows.map(renderLogRow).join("\n");
  renderRowTable();
  $("studio-delete").disabled = !draft.savedAt;
  refreshDerived();
  $("studio").showModal();
}

function blankDataset() {
  const generated = generateDataset({ ...DEFAULT_SPEC, seed: freshSeed() });
  return {
    id: `ds-${Date.now().toString(36)}`,
    name: "",
    ...generated,
  };
}

function freshSeed() {
  return Math.floor(Math.random() * 2 ** 31);
}

// MARK: - The derived panel

/** The digest the current rows imply. Nothing here is stored; it is recomputed. */
export function digestOf(dataset) {
  return digestFromRows(dataset.rows, {
    weekEnding: dataset.weekEnding,
    firstWeek: dataset.firstWeek,
    lastHeadline: dataset.lastHeadline,
    priorCounts: dataset.priorCounts ?? {},
  });
}

function refreshDerived() {
  const digest = digestOf(draft);
  const manifest = manifestFor(digest);
  const panel = $("derived");
  panel.replaceChildren();

  const total = totalReaches(digest);
  const peak = dominantHour(digest.hourHistogram);

  const appTable = el("table", {}, [
    el("tr", {}, [el("th", { text: "app" }), el("th", { text: "reaches" }),
                  el("th", { text: "peak" }), el("th", { text: "comparison" })]),
    ...digest.apps.map((a) => el("tr", {}, [
      el("td", { text: a.app }),
      el("td", { text: String(a.reaches) }),
      el("td", { text: a.peakHour == null ? "—" : String(a.peakHour) }),
      el("td", { text: a.comparison ?? "—" }),
    ])),
  ]);

  const max = Math.max(1, ...digest.hourHistogram);
  const bars = el("div", { class: "histogram" });
  digest.hourHistogram.forEach((n, hour) => {
    const bar = el("i", { title: `${hour}:00 — ${n}` });
    bar.style.height = `${(n / max) * 100}%`;
    if (hour === peak) bar.style.background = "var(--warn)";
    bars.append(bar);
  });

  panel.append(
    el("div", {}, [
      el("div", { class: "note", text: "apps (derived from the rows)" }),
      appTable,
    ]),
    el("div", {}, [
      el("div", { class: "note", text: "hour histogram" }),
      bars,
      el("div", { class: "histogram-labels" }, [
        el("span", { text: "00" }), el("span", { text: "06" }),
        el("span", { text: "12" }), el("span", { text: "18" }),
        el("span", { text: "23" }),
      ]),
    ]),
    el("div", {}, [
      el("div", { class: "note", text: "the week" }),
      el("table", {}, [
        row("reaches", String(total)),
        row("answered", `${loggedAnswers(digest).length} of ${total}`),
        row("evidence floor",
            meetsEvidenceFloor(digest)
              ? `met (${total} ≥ ${EVIDENCE_FLOOR})`
              : `BELOW (${total} < ${EVIDENCE_FLOOR}) — the app would say nothing`),
        row("dominant hour", peak === null ? "none (flat week, no clock card)" : String(peak)),
        row("archetype", archetypeFor(digest)),
        row("cards", manifest.map((m) => m.kind).join(", ")),
      ]),
    ]),
  );
}

function row(label, value) {
  return el("tr", {}, [el("td", { class: "note", text: label }), el("td", { text: value })]);
}

// MARK: - The row table
//
// The same rows as the bulk textarea, one field at a time. The textarea is for
// pasting a week in or out; this is for the edit you actually make most often,
// which is changing what one reach says.

const DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

function renderRowTable() {
  const container = $("rows-table");
  container.replaceChildren();
  const table = el("table");
  table.append(el("tr", {}, [
    el("th", { text: "day" }), el("th", { text: "hour" }), el("th", { text: "min" }),
    el("th", { text: "app" }), el("th", { text: "why (empty = a skip)" }), el("th", {}),
  ]));

  draft.rows.forEach((r, index) => {
    const update = (field) => (event) => {
      const value = event.target.value;
      draft.rows[index][field] = field === "hour" || field === "minute"
        ? Math.max(0, Math.min(field === "hour" ? 23 : 59, Number(value) || 0))
        : value;
      if (field === "day" || field === "hour" || field === "minute") {
        draft.rows = sortRows(draft.rows);
        renderRowTable();
      }
      syncTextarea();
      refreshDerived();
    };

    table.append(el("tr", {}, [
      el("td", {}, [el("select", { onchange: update("day") },
        DAYS.map((d) => el("option", { value: d, text: d, selected: d === r.day })))]),
      el("td", {}, [el("input", {
        type: "number", min: 0, max: 23, value: r.hour, onchange: update("hour"),
      })]),
      el("td", {}, [el("input", {
        type: "number", min: 0, max: 59, value: r.minute, onchange: update("minute"),
      })]),
      el("td", {}, [el("input", {
        type: "text", value: r.app, oninput: update("app"),
      })]),
      el("td", {}, [el("input", {
        class: "words", type: "text", value: r.words ?? "",
        placeholder: "no reason given", oninput: update("words"),
      })]),
      el("td", { class: "drop" }, [el("button", {
        type: "button", text: "×", title: "remove this reach",
        onclick: () => {
          draft.rows.splice(index, 1);
          renderRowTable();
          syncTextarea();
          refreshDerived();
        },
      })]),
    ]));
  });

  container.append(table);
}

function syncTextarea() {
  $("rows-text").value = draft.rows.map(renderLogRow).join("\n");
  $("rows-status").textContent = `${draft.rows.length} rows`;
}

// MARK: - Tabs

function fillSpecControls(spec) {
  const shape = $("gen-shape");
  if (shape.options.length === 0) {
    for (const name of Object.keys(HOUR_SHAPES)) shape.append(el("option", { text: name }));
    for (const name of Object.keys(ANSWER_STYLES)) {
      $("gen-style").append(el("option", { text: name }));
    }
  }
  $("gen-seed").value = spec.seed;
  $("gen-total").value = spec.total;
  shape.value = spec.shape;
  $("gen-style").value = spec.style;
  $("gen-skip").value = spec.skipRate;
  $("gen-weekend").value = spec.weekendSkew;
  $("gen-refrain").value = spec.refrain?.phrase ?? "";
  $("gen-refrain-pct").value = spec.refrain?.everyPercent ?? 0;
  $("gen-apps").value = spec.apps.map((a) => `${a.name}:${a.weight}`).join(", ");
  $("gen-week").value = spec.weekEnding;
  $("gen-prior").value = spec.priorMultiplier;
  $("gen-headline").value = spec.lastHeadline ?? "";
  $("gen-first").checked = spec.firstWeek;
}

function readSpecControls() {
  const apps = $("gen-apps").value.split(",").map((part) => {
    const [name, weight] = part.split(":");
    return { name: (name ?? "").trim(), weight: Number(weight ?? 1) || 1 };
  }).filter((a) => a.name);
  return {
    seed: Number($("gen-seed").value) || 0,
    total: Math.max(1, Number($("gen-total").value) || 1),
    shape: $("gen-shape").value,
    style: $("gen-style").value,
    skipRate: Number($("gen-skip").value) || 0,
    weekendSkew: Number($("gen-weekend").value) || 1,
    refrain: {
      phrase: $("gen-refrain").value,
      everyPercent: Number($("gen-refrain-pct").value) || 0,
    },
    apps: apps.length ? apps : DEFAULT_SPEC.apps,
    weekEnding: $("gen-week").value || DEFAULT_SPEC.weekEnding,
    priorMultiplier: Number($("gen-prior").value) || 0,
    lastHeadline: $("gen-headline").value,
    firstWeek: $("gen-first").checked,
  };
}

function switchTab(name) {
  for (const button of document.querySelectorAll(".tab")) {
    button.classList.toggle("on", button.dataset.tab === name);
  }
  for (const panel of document.querySelectorAll(".tab-panel")) {
    panel.classList.toggle("hidden", panel.dataset.panel !== name);
  }
}

// MARK: - Import

/**
 * The app's own export, sliced to a week. Rows outside the window become the
 * prior counts, which is the only honest way to produce comparison strings for
 * a real week: they are counted, not assumed.
 */
function rowsFromExport(payload, weekEnding) {
  const end = new Date(`${weekEnding}T23:59:59`);
  const start = new Date(end.getTime() - 7 * 86_400_000);
  const priorStart = new Date(end.getTime() - 14 * 86_400_000);
  const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

  const rows = [];
  const priorCounts = {};
  for (const entry of payload.reflections ?? []) {
    const at = new Date(entry.timestamp);
    if (Number.isNaN(at.getTime())) continue;
    if (at > end || at < priorStart) continue;
    if (at < start) {
      priorCounts[entry.app] = (priorCounts[entry.app] ?? 0) + 1;
      continue;
    }
    rows.push({
      day: DAYS[at.getDay()],
      hour: at.getHours(),
      minute: at.getMinutes(),
      app: entry.app,
      words: entry.text ?? "",
    });
  }
  return { rows, priorCounts };
}

// MARK: - Wiring

export function wireStudio() {
  for (const button of document.querySelectorAll(".tab")) {
    button.addEventListener("click", () => switchTab(button.dataset.tab));
  }

  $("gen-reseed").addEventListener("click", () => { $("gen-seed").value = freshSeed(); });

  const showRows = (asTable) => {
    $("rows-table").classList.toggle("hidden", !asTable);
    $("rows-text").classList.toggle("hidden", asTable);
    $("rows-mode-table").classList.toggle("on", asTable);
    $("rows-mode-text").classList.toggle("on", !asTable);
  };
  $("rows-mode-table").addEventListener("click", () => { renderRowTable(); showRows(true); });
  $("rows-mode-text").addEventListener("click", () => { syncTextarea(); showRows(false); });

  $("rows-add").addEventListener("click", () => {
    const last = draft.rows[draft.rows.length - 1];
    draft.rows.push({
      day: last?.day ?? "Mon", hour: last?.hour ?? 21, minute: 0,
      app: last?.app ?? draft.rows[0]?.app ?? "Instagram", words: "",
    });
    draft.rows = sortRows(draft.rows);
    renderRowTable();
    syncTextarea();
    refreshDerived();
  });

  $("gen-run").addEventListener("click", () => {
    const spec = readSpecControls();
    const generated = generateDataset(spec);
    draft = { ...draft, ...generated };
    $("rows-text").value = draft.rows.map(renderLogRow).join("\n");
    renderRowTable();
    $("rows-status").textContent = `${draft.rows.length} rows generated from seed ${spec.seed}`;
    refreshDerived();
    switchTab("edit");
  });

  $("rows-text").addEventListener("input", () => {
    const lines = $("rows-text").value.split("\n").map((l) => l.trim()).filter(Boolean);
    const parsed = [];
    const bad = [];
    lines.forEach((line, i) => {
      const row = parseLogRow(line);
      if (row) parsed.push(row); else bad.push(i + 1);
    });
    draft.rows = sortRows(parsed);
    renderRowTable();
    $("rows-status").textContent = bad.length
      ? `${parsed.length} rows · line${bad.length > 1 ? "s" : ""} ${bad.join(", ")} not parsed ` +
        `(expected "Mon | 9:12pm | Instagram | words")`
      : `${parsed.length} rows`;
    refreshDerived();
  });

  $("import-run").addEventListener("click", () => {
    const status = $("import-status");
    let payload;
    try {
      payload = JSON.parse($("import-text").value);
    } catch (error) {
      status.textContent = `not JSON: ${error.message}`;
      return;
    }

    if (Array.isArray(payload.reflections)) {
      const weekEnding = $("import-week").value || draft.weekEnding;
      const { rows, priorCounts } = rowsFromExport(payload, weekEnding);
      if (rows.length === 0) {
        status.textContent = `no reflections in the week ending ${weekEnding}`;
        return;
      }
      draft.rows = sortRows(rows);
      draft.priorCounts = priorCounts;
      draft.weekEnding = weekEnding;
      draft.firstWeek = Object.keys(priorCounts).length === 0;
      status.textContent =
        `${rows.length} reaches imported; ${Object.keys(priorCounts).length} apps have a ` +
        `prior week. These are real words — this dataset stays on your machine.`;
    } else if (Array.isArray(payload.apps) && Array.isArray(payload.reachLog)) {
      draft.rows = rowsFromDigest(payload);
      draft.priorCounts = priorCountsFromDigest(payload);
      draft.weekEnding = payload.weekEnding;
      draft.firstWeek = Boolean(payload.firstWeek);
      draft.lastHeadline = payload.lastHeadline ?? null;
      status.textContent = `${draft.rows.length} reaches imported from a fixture`;
    } else {
      status.textContent = "unrecognised: expected an export (reflections) or a fixture (apps + reachLog)";
      return;
    }

    $("rows-text").value = draft.rows.map(renderLogRow).join("\n");
    renderRowTable();
    refreshDerived();
    switchTab("edit");
  });

  $("studio-save").addEventListener("click", () => {
    draft.name = $("studio-name").value.trim() || `week of ${draft.weekEnding}`;
    const saved = store.saveDataset(draft);
    $("studio-status").textContent = saved
      ? `saved "${draft.name}"`
      : "could not save — localStorage may be full; download instead";
    if (saved) {
      draft = saved;
      $("studio-delete").disabled = false;
      onSaved(saved);
    }
  });

  $("studio-download").addEventListener("click", () => {
    const name = ($("studio-name").value.trim() || draft.weekEnding)
      .toLowerCase().replace(/[^a-z0-9]+/g, "-");
    store.downloadJSON(`${name}.json`, digestOf(draft));
    $("studio-status").textContent =
      "downloaded in fixture shape. Drop it in AttentionMirror/Review/Fixtures/, " +
      "list it in DigestFixtures.families, and the app's own consistency test will check it.";
  });

  $("studio-write").addEventListener("click", async () => {
    const name = ($("studio-name").value.trim() || draft.weekEnding)
      .toLowerCase().replace(/[^a-z0-9]+/g, "-");
    const result = await store.writeToRepo(
      `lab/datasets/${name}.json`, JSON.stringify(digestOf(draft), null, 2));
    $("studio-status").textContent = result.ok
      ? `wrote lab/datasets/${name}.json (git-ignored)`
      : `could not write: ${result.detail}. Are you serving with lab/serve.mjs?`;
  });

  $("studio-delete").addEventListener("click", () => {
    store.deleteDataset(draft.id);
    $("studio-status").textContent = "deleted";
    $("studio-delete").disabled = true;
    onSaved(null);
    $("studio").close();
  });
}

export function currentDraft() {
  return draft;
}
