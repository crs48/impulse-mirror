#!/usr/bin/env node
// Chromium build of the shared WebExtension (0034). One source of truth —
// AttentionMirrorWebExt/Resources/ (the Safari bundle) — emitted with the two
// Chromium divergences applied:
//
//   1. Manifest: Chrome MV3 rejects the event-page `"background.scripts"` form
//      that iOS Safari REQUIRES (service workers are killed permanently on iOS
//      ~30s after install), so the Chrome variant swaps in `service_worker`.
//      It also drops the `nativeMessaging` permission: on Chromium the native
//      side is the Mac app's localhost bridge (LocalBridgeServer, port 48620),
//      not a registered native-messaging host — and the *absence* of
//      sendNativeMessage is how popup.js detects it should offer pairing.
//   2. JS: Chrome exposes `chrome.*`, not `browser.*` — a one-line alias is
//      prepended to every script.
//
// Usage:  node scripts/webext-build/build.mjs        → dist/webext-chrome/
//         (load unpacked via chrome://extensions, or zip for the Web Store:
//          cd dist/webext-chrome && zip -r ../attention-mirror-chrome.zip .)
//
// Zero dependencies; safe to re-run (clean rebuild each time).

import { cpSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const src = join(root, "AttentionMirrorWebExt", "Resources");
const out = join(root, "dist", "webext-chrome");

const SHIM = 'globalThis.browser ??= globalThis.chrome;\n';

rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });

for (const entry of readdirSync(src)) {
  const from = join(src, entry);
  const to = join(out, entry);

  if (entry === "manifest.json") {
    const manifest = JSON.parse(readFileSync(from, "utf8"));
    manifest.background = { service_worker: "background.js" };
    manifest.permissions = (manifest.permissions || []).filter((p) => p !== "nativeMessaging");
    writeFileSync(to, JSON.stringify(manifest, null, 2) + "\n");
    continue;
  }

  if (entry.endsWith(".js")) {
    writeFileSync(to, SHIM + readFileSync(from, "utf8"));
    continue;
  }

  cpSync(from, to, { recursive: true });
}

console.log(`webext-build: wrote ${out}`);
