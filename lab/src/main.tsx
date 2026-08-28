import { StrictMode } from "react";
import { createRoot } from "react-dom/client";

import { App } from "@/App.tsx";
import { useBench } from "@/store/index.ts";
import "@/index.css";

// The store, reachable for the end-to-end measurements only. Seeding 200 cells
// is the only way to assert the feed is virtualized without spending minutes
// generating them, and there is nothing here a page cannot already do.
declare global {
  interface Window { __benchStore?: typeof useBench }
}
window.__benchStore = useBench;

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
