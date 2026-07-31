// Local persistence for the bench (0057).
//
// Two stores, split by size rather than by taste:
//
//   localStorage — the key, settings, saved datasets, model slates, prompt
//                  drafts. Small, synchronous, survives a reload.
//   IndexedDB    — run history. A sixty-cell run with full decks is megabytes
//                  and localStorage caps out around five.
//
// The key deserves a word. It lives in localStorage by default because this is
// a localhost page with a strict CSP and no third-party code anywhere near it,
// and retyping a key every reload is how people end up pasting it into worse
// places. It is still a secret in a browser: use a DEDICATED OpenRouter key
// with a hard credit limit, and flip "session only" if you are on a machine
// that is not yours.

const NS = "am-bench";
const k = (name) => `${NS}:${name}`;

// MARK: - The key

const KEY_NAME = k("apiKey");
const SESSION_FLAG = k("apiKeySessionOnly");

export function loadKey() {
  return sessionStorage.getItem(KEY_NAME) ?? localStorage.getItem(KEY_NAME) ?? "";
}

export function keyIsSessionOnly() {
  return localStorage.getItem(SESSION_FLAG) === "1";
}

export function saveKey(value, sessionOnly) {
  localStorage.setItem(SESSION_FLAG, sessionOnly ? "1" : "0");
  sessionStorage.removeItem(KEY_NAME);
  localStorage.removeItem(KEY_NAME);
  if (!value) return;
  (sessionOnly ? sessionStorage : localStorage).setItem(KEY_NAME, value);
}

// MARK: - Settings, slates, prompt drafts

export function loadJSON(name, fallback) {
  try {
    const raw = localStorage.getItem(k(name));
    return raw === null ? fallback : JSON.parse(raw);
  } catch {
    return fallback;
  }
}

export function saveJSON(name, value) {
  try {
    localStorage.setItem(k(name), JSON.stringify(value));
    return true;
  } catch (error) {
    console.warn(`bench: could not save ${name}`, error);
    return false;
  }
}

// MARK: - Datasets

/** All saved datasets, newest first. */
export function loadDatasets() {
  const all = loadJSON("datasets", {});
  return Object.values(all).sort((a, b) => (b.savedAt ?? 0) - (a.savedAt ?? 0));
}

export function loadDataset(id) {
  return loadJSON("datasets", {})[id] ?? null;
}

export function saveDataset(dataset) {
  const all = loadJSON("datasets", {});
  all[dataset.id] = { ...dataset, savedAt: Date.now() };
  return saveJSON("datasets", all) ? all[dataset.id] : null;
}

export function deleteDataset(id) {
  const all = loadJSON("datasets", {});
  delete all[id];
  saveJSON("datasets", all);
}

// MARK: - Run history (IndexedDB)

const DB_NAME = `${NS}-runs`;
const DB_VERSION = 1;
let dbPromise = null;

function db() {
  if (dbPromise) return dbPromise;
  dbPromise = new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, DB_VERSION);
    request.onupgradeneeded = () => {
      const database = request.result;
      if (!database.objectStoreNames.contains("cells")) {
        const store = database.createObjectStore("cells", { keyPath: "id" });
        store.createIndex("runId", "runId");
      }
      if (!database.objectStoreNames.contains("runs")) {
        database.createObjectStore("runs", { keyPath: "id" });
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  return dbPromise;
}

async function tx(storeName, mode, work) {
  const database = await db();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction(storeName, mode);
    const result = work(transaction.objectStore(storeName));
    transaction.oncomplete = () => resolve(result?.result ?? result);
    transaction.onerror = () => reject(transaction.error);
  });
}

export async function putCell(cell) {
  // Structured-clone safety: a cell can carry an Error from a failed fetch.
  const clean = JSON.parse(JSON.stringify(cell));
  return tx("cells", "readwrite", (store) => store.put(clean));
}

export async function putRun(run) {
  return tx("runs", "readwrite", (store) => store.put(JSON.parse(JSON.stringify(run))));
}

export async function allRuns() {
  const rows = await tx("runs", "readonly", (store) => store.getAll());
  return (rows ?? []).sort((a, b) => (b.startedAt ?? 0) - (a.startedAt ?? 0));
}

export async function cellsForRun(runId) {
  const database = await db();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction("cells", "readonly");
    const index = transaction.objectStore("cells").index("runId");
    const request = index.getAll(runId);
    request.onsuccess = () => resolve(request.result ?? []);
    request.onerror = () => reject(request.error);
  });
}

export async function clearHistory() {
  await tx("cells", "readwrite", (store) => store.clear());
  await tx("runs", "readwrite", (store) => store.clear());
}

// MARK: - Files

/** Download any object as JSON — how a dataset or a run leaves the browser. */
export function downloadJSON(filename, value) {
  const blob = new Blob([JSON.stringify(value, null, 2)], {
    type: "application/json",
  });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  anchor.href = url;
  anchor.download = filename;
  anchor.click();
  URL.revokeObjectURL(url);
}

/**
 * Write a file into the repo through lab/serve.mjs. Only two path shapes are
 * accepted by the server (prompt versions and lab/datasets/*.json); a plain
 * static server has no PUT at all, which is why this reports rather than
 * throws — the download path is always available as a fallback.
 */
export async function writeToRepo(path, text) {
  try {
    const response = await fetch(`/${path}`, { method: "PUT", body: text });
    if (!response.ok) return { ok: false, detail: await response.text() };
    return { ok: true, detail: await response.text() };
  } catch (error) {
    return { ok: false, detail: String(error?.message ?? error) };
  }
}
