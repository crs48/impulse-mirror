#!/usr/bin/env node
// The JavaScript half of the bench's drift ratchet (0057).
//
// AttentionMirrorTests/DocumentGoldenTests.swift writes lab/goldens/ from the
// Swift originals. This asserts the port in lab/ reproduces them: every
// fixture's document byte for byte, and the request body structurally (the two
// JSON serializers pretty-print differently; what must match is the object).
//
//     node lab/tools/conformance.mjs
//
// A failure here is never "loosen the check". Either the port is wrong, or the
// Swift format moved and the goldens need re-recording with
// scripts/record-goldens.sh before the port is updated to follow.

import { readFile, readdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const FIXTURES = join(ROOT, "AttentionMirror/Review/Fixtures");
const PROMPTS = join(ROOT, "AttentionMirror/Review/Prompts");
const GOLDENS = join(ROOT, "lab/goldens");

const { renderDocument } = await import(pathToModule("lab/document.js"));
const { manifestFor } = await import(pathToModule("lab/composer.js"));
const { requestBody } = await import(pathToModule("lab/openrouter.js"));
const { digestFromRows, rowsFromDigest, priorCountsFromDigest } =
  await import(pathToModule("lab/digest.js"));

// Must match DocumentGoldenTests.bodyFixture and friends.
const BODY_FIXTURE = "freeform-week";
const BODY_MODEL = "openai/gpt-5.4-mini";
const BODY_PROMPT_VERSION = "v10";
const BODY_TEMPERATURE = 0.6;

let failures = 0;
const fail = (label, detail) => {
  failures += 1;
  console.error(`\x1b[31mDRIFT\x1b[0m  ${label}\n       ${detail}\n`);
};

// ---------- documents ----------

const fixtureFiles = (await readdir(FIXTURES))
  .filter((f) => f.endsWith(".json"))
  .sort();

if (fixtureFiles.length === 0) {
  fail("fixtures", `no fixtures found in ${FIXTURES}`);
}

for (const file of fixtureFiles) {
  const name = file.replace(/\.json$/, "");
  const digest = JSON.parse(await readFile(join(FIXTURES, file), "utf8"));
  const goldenPath = join(GOLDENS, `${name}.md`);

  let golden;
  try {
    golden = await readFile(goldenPath, "utf8");
  } catch {
    fail(name, `missing golden ${goldenPath} — run scripts/record-goldens.sh`);
    continue;
  }

  const produced = renderDocument(digest, manifestFor(digest));
  if (produced !== golden) {
    fail(name, firstDifference(produced, golden));
  }
}

// ---------- the request body ----------

{
  const digest = JSON.parse(
    await readFile(join(FIXTURES, `${BODY_FIXTURE}.json`), "utf8"));
  const system = await readFile(
    join(PROMPTS, `review-prompt-${BODY_PROMPT_VERSION}.txt`), "utf8");

  let golden;
  try {
    golden = JSON.parse(await readFile(join(GOLDENS, "request-body.json"), "utf8"));
  } catch {
    golden = null;
    fail("request body", "missing lab/goldens/request-body.json — run scripts/record-goldens.sh");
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
// The bench's editor lets you change reach rows and nothing else, because every
// other field is derived. This is the JS mirror of
// ReviewTests.testFixtureNumbersAgreeWithTheirOwnEvidence: rebuild each fixture
// from its OWN log and assert the derivation lands back on the recorded
// numbers. If it doesn't, an edited fixture would silently disagree with itself.

for (const file of fixtureFiles) {
  const name = file.replace(/\.json$/, "");
  const digest = JSON.parse(await readFile(join(FIXTURES, file), "utf8"));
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
  });
  const p = body.provider ?? {};
  if (p.zdr !== true || p.data_collection !== "deny") {
    fail("provider policy",
         "zdr/data_collection must ride on every request (0053). " +
         `Got ${JSON.stringify(p)}`);
  }
}

// ---------- report ----------

if (failures) {
  console.error(`${failures} conformance failure(s). The bench is measuring a ` +
                `different request than the app sends.`);
  process.exit(1);
}
console.log(`conformance: ${fixtureFiles.length} documents byte-identical to ` +
            `lab/goldens/, request body matches, ${fixtureFiles.length} digests ` +
            `re-derive from their own logs.`);

// ---------- helpers ----------

function pathToModule(rel) {
  return new URL(`file://${join(ROOT, rel)}`).href;
}

/** Line-and-column of the first divergence, with both sides quoted. */
function firstDifference(a, b) {
  let i = 0;
  while (i < a.length && i < b.length && a[i] === b[i]) i += 1;
  const line = a.slice(0, i).split("\n").length;
  const context = (s) => JSON.stringify(s.slice(Math.max(0, i - 40), i + 60));
  return `first difference at line ${line} (offset ${i})\n` +
         `       produced: ${context(a)}\n` +
         `       golden:   ${context(b)}`;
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
function deepDiff(a, b, path) {
  const absent = (v) => v === undefined || v === null;
  if (absent(a) && absent(b)) return null;
  if (Array.isArray(a) !== Array.isArray(b)) return `${path}: array vs non-array`;
  if (Array.isArray(a)) {
    if (a.length !== b.length) return `${path}: length ${a.length} vs ${b.length}`;
    for (let i = 0; i < a.length; i++) {
      const d = deepDiff(a[i], b[i], `${path}[${i}]`);
      if (d) return d;
    }
    return null;
  }
  if (a && b && typeof a === "object" && typeof b === "object") {
    const keys = [...new Set([...Object.keys(a), ...Object.keys(b)])].sort();
    for (const k of keys) {
      if (!(k in a) && !absent(b[k])) return `${path}.${k}: missing in the port`;
      if (!(k in b) && !absent(a[k])) {
        return `${path}.${k}: present in the port, absent in the golden`;
      }
      const d = deepDiff(a[k], b[k], `${path}.${k}`);
      if (d) return d;
    }
    return null;
  }
  if (a !== b) {
    return `${path}: ${JSON.stringify(a)?.slice(0, 120)} vs ` +
           `${JSON.stringify(b)?.slice(0, 120)}`;
  }
  return null;
}
