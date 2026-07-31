import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) },
  },
  test: {
    include: ["test/**/*.test.ts", "test/**/*.test.tsx"],
    // happy-dom is the faster default; fall back to jsdom per-file if a Web API
    // turns out to be missing.
    environment: "happy-dom",
    setupFiles: ["./test/setup.ts"],
    restoreMocks: true,
  },
});
