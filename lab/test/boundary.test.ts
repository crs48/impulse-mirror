// The core boundary (0058).
//
// src/core/ is the only part of the bench pinned to Swift, and the only part
// that must still be correct in five years. It earns that by depending on
// nothing: no React, no store, no DOM. A comment asking people to be careful
// would not survive a busy afternoon; this does.
//
// The second half is just as load-bearing: `node tools/conformance.ts` runs
// under Node's native type stripping, which only handles ERASABLE TypeScript.
// An enum in core/ would break the fidelity check's zero-install property
// without breaking anything a bundler would notice — so it is checked here.

import { readFile, readdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { describe, expect, test } from "vitest";

// fileURLToPath, not .pathname: vitest resolves import.meta.url relative to the
// project root, and .pathname produced "/src/core" here.
const CORE = join(dirname(fileURLToPath(import.meta.url)), "..", "src", "core");

/** Modules the conformance runner imports, which must also be zod-free. */
const ZOD_FREE = ["types.ts", "digest.ts", "composer.ts", "document.ts", "request.ts"];

const FORBIDDEN_IMPORTS: [RegExp, string][] = [
  [/from\s+["']react/, "React"],
  [/from\s+["']zustand/, "Zustand"],
  [/from\s+["']\.\.\/(store|run|components|lib)\//, "an outer layer"],
  [/from\s+["']@base-ui/, "a UI library"],
];

const FORBIDDEN_GLOBALS: [RegExp, string][] = [
  [/\bdocument\.(getElementById|querySelector|createElement)\b/, "the DOM"],
  [/\blocalStorage\b/, "localStorage"],
  [/\bsessionStorage\b/, "sessionStorage"],
  [/\bwindow\./, "window"],
];

/**
 * Erasable-syntax violations. Node's type stripper rejects all of these, and
 * the failure mode is that `pnpm conformance` stops working while `pnpm test`
 * still passes — which is exactly the kind of silent loss worth a test.
 */
const NON_ERASABLE: [RegExp, string][] = [
  [/^\s*(export\s+)?(const\s+)?enum\s/m, "an enum"],
  [/^\s*@[A-Za-z]/m, "a decorator"],
  [/^\s*(export\s+)?namespace\s/m, "a namespace"],
  [/constructor\s*\([^)]*\b(private|public|protected|readonly)\s/, "a parameter property"],
];

async function coreFiles(): Promise<string[]> {
  return (await readdir(CORE)).filter((f) => f.endsWith(".ts"));
}

describe("src/core/ depends on nothing", () => {
  test("no framework, store, or DOM imports", async () => {
    for (const file of await coreFiles()) {
      const source = await readFile(join(CORE, file), "utf8");
      for (const [pattern, what] of FORBIDDEN_IMPORTS) {
        expect(source, `core/${file} imports ${what}`).not.toMatch(pattern);
      }
      for (const [pattern, what] of FORBIDDEN_GLOBALS) {
        expect(source, `core/${file} touches ${what}`).not.toMatch(pattern);
      }
    }
  });

  test("the conformance runner's modules are zod-free", async () => {
    for (const file of ZOD_FREE) {
      const source = await readFile(join(CORE, file), "utf8");
      expect(source, `core/${file} imports zod, which would make ` +
        `\`node tools/conformance.ts\` need an install`).not.toMatch(/from\s+["']zod/);
    }
  });

  test("every core module is erasable TypeScript", async () => {
    for (const file of await coreFiles()) {
      const source = await readFile(join(CORE, file), "utf8");
      for (const [pattern, what] of NON_ERASABLE) {
        expect(source, `core/${file} uses ${what}; Node cannot strip it, and ` +
          `\`node tools/conformance.ts\` would stop running`).not.toMatch(pattern);
      }
    }
  });

  test("no .js imports survived the port", async () => {
    for (const file of await coreFiles()) {
      const source = await readFile(join(CORE, file), "utf8");
      expect(source, `core/${file} imports a .js path`).not.toMatch(/from\s+["'][^"']+\.js["']/);
    }
  });
});
