import { defineConfig } from "@playwright/test";

// The bench's end-to-end tests (0058), against the OFFLINE stand-in.
//
// They run against `pnpm preview` — the strict-CSP build — on purpose: that is
// the artefact a real key is ever used with, so it is the one worth proving
// loads and works under the policy it ships with.
export default defineConfig({
  testDir: "./e2e",
  fullyParallel: false,
  workers: 1,
  timeout: 60_000,
  use: {
    baseURL: "http://localhost:8788",
    trace: "retain-on-failure",
  },
  webServer: {
    command: "pnpm build && pnpm preview",
    url: "http://localhost:8788",
    reuseExistingServer: !process.env.CI,
    timeout: 120_000,
  },
});
