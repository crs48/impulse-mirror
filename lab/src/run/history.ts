// Run history, in IndexedDB (0057's store.js, TypeScript in 0058).
//
// Not localStorage and not the Zustand store: a sixty-cell run with full decks
// is megabytes, and localStorage caps out around five. Cells are written as
// they settle, so a run survives a reload even mid-flight.
//
// This is also what baselines read from — pin a run, and a later run can be
// diffed against it slot by slot.

import type { Cell } from "../core/types.ts";

export interface RunRecord {
  id: string;
  startedAt: number;
  promptVersion: string;
  budget: number;
  experiment: boolean;
}

const DB_NAME = "am-bench-runs";
const DB_VERSION = 1;
let dbPromise: Promise<IDBDatabase> | null = null;

function db(): Promise<IDBDatabase> {
  dbPromise ??= new Promise((resolve, reject) => {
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

async function withStore<T>(
  name: "cells" | "runs",
  mode: IDBTransactionMode,
  work: (store: IDBObjectStore) => IDBRequest<T>,
): Promise<T | undefined> {
  try {
    const database = await db();
    return await new Promise<T | undefined>((resolve, reject) => {
      const transaction = database.transaction(name, mode);
      const request = work(transaction.objectStore(name));
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  } catch (error) {
    // History is a convenience. Losing it must never take the run down with it.
    console.warn("[bench] history unavailable", error);
    return undefined;
  }
}

/** Structured-clone safety: a cell can carry an Error from a failed fetch. */
function plain<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T;
}

export async function recordCell(cell: Cell): Promise<void> {
  await withStore("cells", "readwrite", (store) => store.put(plain(cell)));
}

export async function recordRun(run: RunRecord): Promise<void> {
  await withStore("runs", "readwrite", (store) => store.put(plain(run)));
}

export async function allRuns(): Promise<RunRecord[]> {
  const rows = await withStore<RunRecord[]>("runs", "readonly",
    (store) => store.getAll() as IDBRequest<RunRecord[]>);
  return (rows ?? []).sort((a, b) => b.startedAt - a.startedAt);
}

export async function cellsForRun(runId: string): Promise<Cell[]> {
  try {
    const database = await db();
    return await new Promise<Cell[]>((resolve, reject) => {
      const transaction = database.transaction("cells", "readonly");
      const index = transaction.objectStore("cells").index("runId");
      const request = index.getAll(runId) as IDBRequest<Cell[]>;
      request.onsuccess = () => resolve(request.result ?? []);
      request.onerror = () => reject(request.error);
    });
  } catch {
    return [];
  }
}

export async function clearHistory(): Promise<void> {
  await withStore("cells", "readwrite", (store) => store.clear());
  await withStore("runs", "readwrite", (store) => store.clear());
}
