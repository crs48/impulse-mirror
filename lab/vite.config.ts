import { fileURLToPath } from "node:url";
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import { benchServer } from "./server/plugin.ts";

// The bench (0058). Root is lab/, but the page reads the REPO's prompts and
// fixtures live off disk — benchServer() is what makes that work in dev and in
// preview alike, along with the prompt write-back and the offline provider.
export default defineConfig({
  plugins: [react(), tailwindcss(), benchServer()],
  resolve: {
    alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) },
  },
  server: { port: 8787, strictPort: true },
  preview: { port: 8788, strictPort: true },
  build: {
    outDir: "dist",
    license: { fileName: "licenses/browser-dependencies.md" },
    // No asset becomes a data: URI, so the shipped policy can keep `img-src`
    // down to 'self' instead of admitting data: for the sake of a small SVG.
    assetsInlineLimit: 0,
  },
});
