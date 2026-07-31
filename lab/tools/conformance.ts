#!/usr/bin/env node
// The JavaScript half of the bench's drift ratchet (0057; TypeScript in 0058).
//
// AttentionMirrorTests/DocumentGoldenTests.swift writes lab/goldens/ from the
// Swift originals. This asserts the port in src/core/ reproduces them: every
// fixture's document byte for byte, the request body structurally (the two JSON
// serializers pretty-print differently; what must match is the object), and
// every fixture's digest re-derived from its own reach log.
//
//     node lab/tools/conformance.ts
//
// RUNS WITH NO INSTALL, and that is a requirement rather than a nicety. Node
// strips TypeScript natively, so the check that proves the bench is honest
// needs no package manager, no lockfile, and no network — exactly as it did
// when the bench had no dependencies at all. The price is that everything it
// imports must be ERASABLE TypeScript: no enums, no decorators, no parameter
// properties, no namespaces, no JSX. src/core/ obeys that, and
// test/boundary.test.ts checks that it still does.
//
// This is also why the modules below are the zod-free ones. openrouter.ts
// imports zod; request.ts, which owns the body, does not.
//
// A failure here is never "loosen the check". Either the port is wrong, or the
// Swift format moved and the goldens need re-recording with
// scripts/record-goldens.sh before the port is updated to follow.

import { readFile, readdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

import { renderDocument } from "../src/core/document.ts";
import { manifestFor } from "../src/core/composer.ts";
import { requestBody } from "../src/core/request.ts";
import {
  digestFromRows, priorCountsFromDigest, rowsFromDigest,
} from "../src/core/digest.ts";
import type { WeeklyDigest } from "../src/core/types.ts";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const FIXTURES = join(ROOT, "AttentionMirror/Review/Fixtures");
const PROMPTS = join(ROOT, "AttentionMirror/Review/Prompts");
const GOLDENS = join(ROOT, "lab/goldens");

// Must match DocumentGoldenTests.bodyFixture and friends.
const BODY_FIXTURE = "freeform-week";
const BODY_MODEL = "openai/gpt-5.4-mini";
const BODY_PROMPT_VERSION = "v10";
const BODY_TEMPERATURE = 0.6;

export interface Failure { label: string; detail: string }

export async function runConformance(): Promise<Failure[]> {
  const failures: Failure[] = [];
  const fail = (label: string, detail: string) => failures.push({ label, detail });

  const fixtureFiles = (await readdir(FIXTURES))
    .filter((f) => f.endsWith(".json"))
    .sort();

  if (fixtureFiles.length === 0) {
    fail("fixtures", `no fixtures found in ${FIXTURES}`);
  }

  // ---------- documents ----------

  for (const file of fixtureFiles) {
    const name = file.replace(/\.json$/, "");
    const digest = JSON.parse(
      await readFile(join(FIXTURES, file), "utf8")) as WeeklyDigest;
    const goldenPath = join(GOLDENS, `${name}.md`);

    let golden: string;
    try {
      golden = await readFile(goldenPath, "utf8");
    } catch {
      fail(name, `missing golden ${goldenPath} — run scripts/record-goldens.sh`);
      continue;
    }

    const produced = renderDocument(digest, manifestFor(digest));
    if (produced !== golden) fail(name, firstDifference(produced, golden));
  }

  // ---------- the request body ----------

  {
    const digest = JSON.parse(
      await readFile(join(FIXTURES, `${BODY_FIXTURE}.json`), "utf8")) as WeeklyDigest;
    const system = await readFile(
      join(PROMPTS, `review-prompt-${BODY_PROMPT_VERSION}.txt`), "utf8");

    let golden: unknown = null;
    try {
      golden = JSON.parse(await readFile(join(GOLDENS, "request-body.json"), "utf8"));
    } catch {
      fail("request body",
        "missing lab/goldens/request-body.json — run scripts/record-goldens.sh");
    }

    if (golden) {
      const produced = requestBody({
        model: BODY_MODEL,
        system,
        document: renderDocument(digest, manifestFor(digest)),
        deck: true,
        temperature: BODY_TEMPERATURE,
        allowReasoning: true,
      });
      const diff = deepDiff(produced, golden, "$");
      if (diff) fail("request body", diff);
    }
  }

  // ---------- derived-never-typed ----------
  //
  // The bench's editor lets you change reach rows and nothing else, because
  // every other field is derived. This is the mirror of
  // ReviewTests.testFixtureNumbersAgreeWithTheirOwnEvidence: rebuild each
  // fixture from its OWN log and assert the derivation lands back on the
  // recorded numbers.

  for (const file of fixtureFiles) {
    const name = file.replace(/\.json$/, "");
    const digest = JSON.parse(
      await readFile(join(FIXTURES, file), "utf8")) as WeeklyDigest;
    if (!digest.reachLog?.length) continue;

    const rebuilt = digestFromRows(rowsFromDigest(digest), {
      weekEnding: digest.weekEnding,
      firstWeek: digest.firstWeek,
      lastHeadline: digest.lastHeadline ?? null,
      priorCounts: priorCountsFromDigest(digest),
    });

    const diff = deepDiff(rebuilt, digest, "$");
    if (diff) fail(`${name} (derivation)`, diff);
  }

  // ---------- the guardrail that must never be relaxed ----------

  {
    const body = requestBody({
      model: "x/y", system: "s", document: "d", deck: true,
      temperature: 0.6, allowReasoning: true,
    }) as { provider?: Record<string, unknown> };
    const p = body.provider ?? {};
    if (p.zdr !== true || p.data_collection !== "deny") {
      fail("provider policy",
        "zdr/data_collection must ride on every request (0053). "
        + `Got ${JSON.stringify(p)}`);
    }
  }

  return failures;
}

/** Line-and-column of the first divergence, with both sides quoted. */
export function firstDifference(a: string, b: string): string {
  let i = 0;
  while (i < a.length && i < b.length && a[i] === b[i]) i += 1;
  const line = a.slice(0, i).split("\n").length;
  const context = (s: string) =>
    JSON.stringify(s.slice(Math.max(0, i - 40), i + 60));
  return `first difference at line ${line} (offset ${i})\n`
    + `       produced: ${context(a)}\n`
    + `       golden:   ${context(b)}`;
}

/**
 * The first structurally differing path, or null.
 *
 * An absent key and an explicit `null` compare EQUAL, because on the Swift side
 * they are the same thing: synthesized Codable writes nothing for a nil
 * optional and reads a JSON null back into one. `first-week.json` stores
 * `"comparison": null`; a digest derived from its rows omits the key. Both mean
 * "there is no prior week", and the document each produces is identical.
 */
export function deepDiff(a: unknown, b: unknown, path: string): string | null {
  const absent = (v: unknown) => v === undefined || v === null;
  if (absent(a) && absent(b)) return null;
  if (Array.isArray(a) !== Array.isArray(b)) return `${path}: array vs non-array`;
  if (Array.isArray(a) && Array.isArray(b)) {
    if (a.length !== b.length) return `${path}: length ${a.length} vs ${b.length}`;
    for (let i = 0; i < a.length; i++) {
      const d = deepDiff(a[i], b[i], `${path}[${i}]`);
      if (d) return d;
    }
    return null;
  }
  if (a && b && typeof a === "object" && typeof b === "object") {
    const ra = a as Record<string, unknown>;
    const rb = b as Record<string, unknown>;
    const keys = [...new Set([...Object.keys(ra), ...Object.keys(rb)])].sort();
    for (const k of keys) {
      if (!(k in ra) && !absent(rb[k])) return `${path}.${k}: missing in the port`;
      if (!(k in rb) && !absent(ra[k])) {
        return `${path}.${k}: present in the port, absent in the golden`;
      }
      const d = deepDiff(ra[k], rb[k], `${path}.${k}`);
      if (d) return d;
    }
    return null;
  }
  if (a !== b) {
    return `${path}: ${JSON.stringify(a)?.slice(0, 120)} vs `
      + `${JSON.stringify(b)?.slice(0, 120)}`;
  }
  return null;
}

export const FIXTURE_DIR = FIXTURES;

// Run directly (`node lab/tools/conformance.ts`) rather than imported by the
// vitest suite, which reports the same failures with the rest of the tests.
if (process.argv[1] && import.meta.url.endsWith(process.argv[1].split("/").pop() ?? "")) {
  const failures = await runConformance();
  for (const { label, detail } of failures) {
    console.error(`\x1b[31mDRIFT\x1b[0m  ${label}\n       ${detail}\n`);
  }
  if (failures.length) {
    console.error(`${failures.length} conformance failure(s). The bench is `
      + `measuring a different request than the app sends.`);
    process.exit(1);
  }
  const count = (await readdir(FIXTURES)).filter((f) => f.endsWith(".json")).length;
  console.log(`conformance: ${count} documents byte-identical to lab/goldens/, `
    + `request body matches, ${count} digests re-derive from their own logs.`);
}
