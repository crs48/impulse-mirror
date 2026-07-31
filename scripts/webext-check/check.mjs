#!/usr/bin/env node
// WebExtension logic harness (0033/0034). Runs the REAL content.js — both the
// Safari source and, when present, the Chrome build emitted by
// scripts/webext-build — inside `node:vm` with a minimal DOM/browser stub, and
// asserts the match/grace/interstitial behavior: domain vs subdomain vs the
// suffix trap, page scope, pass/bounce grace, cold-storage rule pull, and
// proceed granting a pass. Web targets exist to intercept, not to measure stays
// (0054), so the harness also holds the line that nothing here starts a timer.
//
// It also checks the manifest's shape, because App Store validation does: a
// missing `icons` field rejected the whole build (ITMS 90849), and the appex is
// the last place you find that out.
//
// Usage: node scripts/webext-check/check.mjs   (exit 0 = all green)

import { readFileSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const RESOURCES = join(root, "AttentionMirrorWebExt", "Resources");
const SAFARI_SRC = join(RESOURCES, "content.js");
const MANIFEST = join(RESOURCES, "manifest.json");
const CHROME_SRC = join(root, "dist", "webext-chrome", "content.js");

let failures = 0;
const results = [];
function check(name, cond) {
  results.push(`${cond ? "ok " : "FAIL"} ${name}`);
  if (!cond) failures += 1;
}

/// Build a fresh stubbed page + extension environment, run content.js in it,
/// flush microtasks, and hand back the observable state.
async function run(source, { url, storage = {}, nativeReplies = {} }) {
  const u = new URL(url);
  const sent = [];
  const shadowButtons = {};
  const state = {
    overlayShown: false,
    overlayRemoved: false,
    intervals: 0,
    docListeners: {},
    store: JSON.parse(JSON.stringify(storage)),
    sent,
    shadowButtons,
  };

  const documentStub = {
    hidden: false,
    documentElement: {
      appendChild: () => { state.overlayShown = true; },
      style: {},
    },
    createElement: () => ({
      attachShadow: () => ({
        set innerHTML(_) {},
        querySelector: (sel) => {
          const btn = { addEventListener: (evt, fn) => { shadowButtons[sel] = fn; } };
          return btn;
        },
      }),
      remove: () => { state.overlayRemoved = true; },
    }),
    addEventListener: (evt, fn) => { (state.docListeners[evt] ||= []).push(fn); },
  };

  const browserStub = {
    storage: {
      local: {
        get: async (keys) => {
          const wanted = Array.isArray(keys) ? keys : [keys];
          return Object.fromEntries(wanted.filter((k) => k in state.store).map((k) => [k, state.store[k]]));
        },
        set: async (obj) => { Object.assign(state.store, obj); },
      },
    },
    runtime: {
      sendMessage: async (msg) => {
        sent.push(msg);
        return nativeReplies[msg.kind] ?? null;
      },
    },
  };

  const sandbox = {
    browser: browserStub,
    chrome: browserStub,          // the Chrome build's prepended shim aliases this
    document: documentStub,
    location: { hostname: u.hostname, pathname: u.pathname, href: url },
    history: { length: 1 },
    setInterval: () => { state.intervals += 1; return 0; },
    addEventListener: () => {},   // window-level (pagehide) — recorded nowhere, inert
    setTimeout, clearTimeout, Date, Math, URL, JSON, console, Promise,
    encodeURIComponent, globalThis: undefined,
  };
  sandbox.window = sandbox;       // window.top === window (top frame)
  sandbox.window.top = sandbox;
  sandbox.globalThis = sandbox;

  vm.runInNewContext(source, sandbox, { filename: "content.js" });
  // Flush the async main: a few macrotask turns cover every await chain.
  for (let i = 0; i < 8; i += 1) await new Promise((r) => setTimeout(r, 0));
  return state;
}

async function suite(label, source) {
  const nowSec = Date.now() / 1000;
  const rules = (over = {}) => [{
    id: "11111111-1111-1111-1111-111111111111", host: "reddit.com", path: "",
    scope: "domain", passMinutes: 10, ...over,
  }];

  let s = await run(source, { url: "https://reddit.com/r/all", storage: { rules: rules() } });
  check(`${label}: domain rule intercepts the apex host`, s.overlayShown);

  s = await run(source, { url: "https://m.reddit.com/", storage: { rules: rules() } });
  check(`${label}: domain rule intercepts subdomains`, s.overlayShown);

  s = await run(source, { url: "https://evilreddit.com/", storage: { rules: rules() } });
  check(`${label}: suffix trap — evilreddit.com does NOT match reddit.com`, !s.overlayShown);

  const pageRules = rules({ scope: "page", path: "/r/aww", host: "reddit.com" });
  s = await run(source, { url: "https://reddit.com/r/aww", storage: { rules: pageRules } });
  check(`${label}: page rule intercepts its exact page`, s.overlayShown);
  s = await run(source, { url: "https://reddit.com/r/news", storage: { rules: pageRules } });
  check(`${label}: page rule ignores the rest of the domain`, !s.overlayShown);

  s = await run(source, {
    url: "https://reddit.com/",
    storage: { rules: rules(), passes: { "11111111-1111-1111-1111-111111111111": nowSec + 300 } },
  });
  check(`${label}: active pass suppresses the prompt`, !s.overlayShown);
  check(`${label}: an active pass starts no timer`, s.intervals === 0);

  s = await run(source, {
    url: "https://reddit.com/",
    storage: { rules: rules(), bounces: { "11111111-1111-1111-1111-111111111111": nowSec + 30 } },
  });
  check(`${label}: bounce window suppresses re-prompting`, !s.overlayShown);

  s = await run(source, {
    url: "https://reddit.com/",
    storage: {},
    nativeReplies: { pullRules: { rules: rules(), passes: {} } },
  });
  check(`${label}: cold storage pulls rules from native, then intercepts`,
        s.overlayShown && s.sent.some((m) => m.kind === "pullRules"));

  s = await run(source, {
    url: "https://reddit.com/",
    storage: { rules: rules() },
    nativeReplies: { checkPass: { passUntil: nowSec + 300 } },
  });
  check(`${label}: an app-granted pass (checkPass) suppresses the prompt`, !s.overlayShown);

  s = await run(source, { url: "https://reddit.com/", storage: { rules: rules() } });
  await s.shadowButtons[".proceed"]?.();
  await new Promise((r) => setTimeout(r, 0));
  check(`${label}: Proceed grants a local pass`,
        typeof s.store.passes?.["11111111-1111-1111-1111-111111111111"] === "number");
  check(`${label}: Proceed reports to native and lifts the overlay`,
        s.sent.some((m) => m.kind === "proceed") && s.overlayRemoved);
  // 0054 — time-on-site is gone. Proceeding hands the page back and measures
  // nothing; a timer reappearing here means duration logging crept back in.
  check(`${label}: Proceed starts no timer`, s.intervals === 0);
  check(`${label}: no duration slice is ever reported to native`,
        !s.sent.some((m) => /visit|slice|duration/i.test(m.kind ?? "")));
}

/// Read a PNG's IHDR and return [width, height]; null if it isn't a PNG.
function pngSize(path) {
  const buf = readFileSync(path);
  if (buf.length < 24 || buf.readUInt32BE(0) !== 0x89504e47) return null;
  return [buf.readUInt32BE(16), buf.readUInt32BE(20)];
}

/// The manifest shape App Store validation enforces. `icons` is REQUIRED, its
/// keys must be numeric strings, and every value must resolve to a real file in
/// the bundle — Resources/ is copied FLAT into the appex root, so a path with a
/// directory in it would point at nothing once bundled.
function manifestSuite() {
  const manifest = JSON.parse(readFileSync(MANIFEST, "utf8"));

  for (const [field, icons] of [
    ["icons", manifest.icons],
    ["action.default_icon", manifest.action?.default_icon],
  ]) {
    check(`manifest: ${field} is present`, icons && typeof icons === "object");
    if (!icons) continue;

    const keys = Object.keys(icons);
    check(`manifest: ${field} keys are all numeric`,
          keys.length > 0 && keys.every((k) => /^\d+$/.test(k)));

    for (const [size, file] of Object.entries(icons)) {
      check(`manifest: ${field}["${size}"] is a flat filename`,
            typeof file === "string" && !file.includes("/"));
      const path = join(RESOURCES, file);
      if (!existsSync(path)) {
        check(`manifest: ${field}["${size}"] → ${file} exists`, false);
        continue;
      }
      const dims = pngSize(path);
      check(`manifest: ${file} is a ${size}×${size} PNG`,
            dims !== null && dims[0] === Number(size) && dims[1] === Number(size));
    }
  }
}

manifestSuite();
await suite("safari", readFileSync(SAFARI_SRC, "utf8"));
if (existsSync(CHROME_SRC)) {
  await suite("chrome", readFileSync(CHROME_SRC, "utf8"));
} else {
  results.push("skip chrome build not present — run scripts/webext-build/build.mjs first");
}

console.log(results.join("\n"));
console.log(failures === 0 ? "\nall green" : `\n${failures} FAILURE(S)`);
process.exit(failures === 0 ? 0 : 1);
