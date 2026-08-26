import { StrictMode, useEffect, useState } from "react";
import { createRoot } from "react-dom/client";

import { App } from "@/App.tsx";
import { PackPreview } from "@/components/packs/PackPreview.tsx";
import { useBench } from "@/store/index.ts";
import "@/index.css";

// The store, reachable for the end-to-end measurements only. Seeding 200 cells
// is the only way to assert the feed is virtualized without spending minutes
// generating them, and there is nothing here a page cannot already do.
declare global {
  interface Window { __benchStore?: typeof useBench }
}
window.__benchStore = useBench;

// Two pages, one bundle: the bench at #/ and the pack preview (WP1) at
// #/packs. A hash route needs no router dependency and keeps the plugin's
// single-page serving untouched.
function Root() {
  const [hash, setHash] = useState(window.location.hash);
  useEffect(() => {
    const onHashChange = () => setHash(window.location.hash);
    window.addEventListener("hashchange", onHashChange);
    return () => window.removeEventListener("hashchange", onHashChange);
  }, []);
  return hash.startsWith("#/packs") ? <PackPreview /> : <App />;
}

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <Root />
  </StrictMode>,
);
