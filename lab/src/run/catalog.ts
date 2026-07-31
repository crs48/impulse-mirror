// Loading the model catalog (0058).
//
// Its own module rather than an export from Rail.tsx: a non-component export
// from a component file breaks Vite's Fast Refresh, which turns every rail edit
// into a full reload.

import { fetchModels } from "../core/openrouter.ts";
import { useBench } from "../store/index.ts";
import { API_BASE, OFFLINE } from "./mode.ts";

export async function refreshCatalog(): Promise<void> {
  const s = useBench.getState();
  const key = s.apiKey.trim() || (OFFLINE ? "offline" : "");
  if (!key) return;
  s.setCatalogLoading(true);
  try {
    s.setModels(await fetchModels(key, API_BASE));
  } catch (error) {
    s.setCatalogError(String((error as { message?: string })?.message ?? error));
  } finally {
    useBench.getState().setCatalogLoading(false);
  }
}
