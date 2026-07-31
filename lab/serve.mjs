#!/usr/bin/env node
// The bench's dev server (0057). Zero dependencies, on purpose: this page holds
// an OpenRouter key, and the smallest possible amount of code should be near it.
//
//     node lab/serve.mjs           # http://localhost:8787/lab/
//     PORT=9000 node lab/serve.mjs
//
// It serves the REPO ROOT, not lab/. That is the whole trick: the page fetches
// AttentionMirror/Review/Prompts/*.txt and AttentionMirror/Review/Fixtures/*.json
// straight off disk, so editing a prompt in your editor and hitting reload is
// the entire iteration loop, and no prompt text is ever duplicated into lab/.
//
// `python3 -m http.server 8787` works just as well for reading. This adds two
// things that a plain static server cannot do:
//
//   * PUT /AttentionMirror/Review/Prompts/review-prompt-vN.txt — save a prompt
//     draft from the browser straight into the repo. Path-allowlisted to that
//     one directory and that one filename shape; every other write is refused.
//   * PUT /lab/datasets/<name>.json — same, for a dataset you want on disk
//     rather than in localStorage. Git-ignored, because a dataset can hold a
//     real person's own words.
//
// Bound to 127.0.0.1 and never anything else. There is no auth here, and the
// write endpoints are a remote-code-adjacent hazard on a shared network.

import { createServer } from "node:http";
import { readFile, writeFile, mkdir, stat } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join, normalize, extname } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const PORT = Number(process.env.PORT ?? 8787);
const HOST = "127.0.0.1";

/** The only paths a browser may write to, as full-match patterns. */
const WRITABLE = [
  /^AttentionMirror\/Review\/Prompts\/review-prompt-v\d{1,3}\.txt$/,
  /^lab\/datasets\/[A-Za-z0-9._-]{1,64}\.json$/,
];

const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".txt": "text/plain; charset=utf-8",
  ".md": "text/plain; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
};

/** Resolve a URL path to a repo-relative path, refusing anything that escapes. */
function resolve(urlPath) {
  const decoded = decodeURIComponent(urlPath.split("?")[0]);
  const rel = normalize(decoded).replace(/^(\.\.(\/|\\|$))+/, "").replace(/^\/+/, "");
  if (rel.includes("..")) return null;
  return rel;
}

const server = createServer(async (req, res) => {
  const rel = resolve(req.url ?? "/");
  if (rel === null) return send(res, 400, "bad path");

  if (rel.startsWith("__fake/v1/")) return handleFake(req, res, rel);
  if (req.method === "PUT") return handlePut(req, res, rel);
  if (req.method !== "GET" && req.method !== "HEAD") {
    return send(res, 405, "method not allowed");
  }

  let target = rel === "" ? "lab/index.html" : rel;
  try {
    if ((await stat(join(ROOT, target))).isDirectory()) {
      target = join(target, "index.html");
    }
  } catch {
    // Fall through to the read, which produces the 404.
  }

  try {
    const body = await readFile(join(ROOT, target));
    res.writeHead(200, {
      "Content-Type": TYPES[extname(target)] ?? "application/octet-stream",
      // The bench reads live files; a cached prompt is the one bug that would
      // waste the most time.
      "Cache-Control": "no-store",
    });
    res.end(req.method === "HEAD" ? undefined : body);
  } catch {
    send(res, 404, `not found: ${target}`);
  }
});

async function handlePut(req, res, rel) {
  if (!WRITABLE.some((pattern) => pattern.test(rel))) {
    return send(res, 403,
      `refusing to write ${rel}. The bench may only write prompt versions and ` +
      `lab/datasets/*.json.`);
  }
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(chunk);
    if (chunks.reduce((n, c) => n + c.length, 0) > 2_000_000) {
      return send(res, 413, "too large");
    }
  }
  try {
    const full = join(ROOT, rel);
    await mkdir(dirname(full), { recursive: true });
    await writeFile(full, Buffer.concat(chunks));
    console.log(`wrote ${rel}`);
    send(res, 200, `wrote ${rel}`);
  } catch (error) {
    send(res, 500, String(error?.message ?? error));
  }
}

// MARK: - The offline provider
//
// A stand-in for OpenRouter at /__fake/v1, reached by opening the bench with
// `?fake=1`. Same-origin, so the page's CSP allows it without opening a hole
// for anywhere else.
//
// This exists for the same reason OpenRouterClient carries a DEBUG-only
// `-openRouterBaseURL` override (0056): the parts of the bench most worth
// testing — the queue, the ladder, the budget cap, the incomplete-deck verdict,
// the 429 backoff — are exactly the parts that cost money to exercise against
// the real thing, and several of them only fire on failures a real provider
// will not produce on demand.
//
// The failure mode is chosen by the model id, so a slate of fake models drives
// every branch in one run:
//
//   fake/good          a complete, clean deck
//   fake/incomplete    a deck missing its ownWords slot (0056: a failed week)
//   fake/stray         copy quoting a number that is nowhere in the digest
//   fake/rate-limited  429 twice, then success — the backoff path
//   fake/broke         402, which must stop the whole run
//   fake/no-endpoint   404 on every rung of the relaxation ladder
//   fake/slow          two seconds, for watching concurrency work

const FAKE_MODELS = [
  ["fake/good", 0.0000004],
  ["fake/incomplete", 0.0000004],
  ["fake/stray", 0.0000004],
  ["fake/rate-limited", 0.0000004],
  ["fake/broke", 0.0000004],
  ["fake/no-endpoint", 0.0000004],
  ["fake/slow", 0.000002],
];

const rateLimitHits = new Map();
/** Every request the stand-in has seen, for inspection at /__fake/received. */
const received = [];

async function handleFake(req, res, rel) {
  if (rel.endsWith("/received")) {
    if (req.method === "DELETE") { received.length = 0; return json(res, 200, { cleared: true }); }
    return json(res, 200, { requests: received });
  }
  if (rel.endsWith("/models")) {
    return json(res, 200, {
      data: FAKE_MODELS.map(([id, price]) => ({
        id,
        name: `${id} (offline stand-in)`,
        pricing: { prompt: String(price), completion: String(price * 3) },
        context_length: 128_000,
        supported_parameters: ["structured_outputs", "reasoning"],
      })),
    });
  }
  if (!rel.endsWith("/chat/completions")) return send(res, 404, "no such fake route");

  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  let body = {};
  try {
    body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch { /* an unparseable body is its own answer below */ }

  const model = body.model ?? "";
  const kinds = cardKindsFrom(body);

  // The privacy guardrail, enforced rather than trusted. Every rung of the
  // relaxation ladder must still carry zdr + data_collection: deny (0053); only
  // require_parameters may be given up. Refusing here means a regression shows
  // up the first time anyone runs the offline harness, instead of silently
  // shipping someone's reflections to an endpoint allowed to keep them.
  received.push({ model, provider: body.provider ?? null, reasoning: body.reasoning ?? null });
  const policy = body.provider ?? {};
  if (policy.zdr !== true || policy.data_collection !== "deny") {
    return json(res, 400, {
      error: {
        message: "the bench sent a request without the zdr/data_collection " +
                 `policy: ${JSON.stringify(policy)}`,
      },
    });
  }

  if (model === "fake/broke") return json(res, 402, { error: { message: "Insufficient credits" } });
  if (model === "fake/no-endpoint") {
    return json(res, 404, { error: { message: "No endpoints found matching your data policy" } });
  }
  if (model === "fake/rate-limited") {
    const hits = (rateLimitHits.get(model) ?? 0) + 1;
    rateLimitHits.set(model, hits);
    if (hits % 3 !== 0) {
      res.setHeader("Retry-After", "1");
      return json(res, 429, { error: { message: "Rate limit exceeded" } });
    }
  }
  if (model === "fake/slow") await new Promise((r) => setTimeout(r, 2000));

  const stray = model === "fake/stray";
  const cards = kinds
    .filter((kind) => !(model === "fake/incomplete" && kind === "ownWords"))
    .map((kind) => ({
      kind,
      title: kind === "essay" ? "The week, offline" : `${kind} title`,
      caption: stray
        ? "A number that is not in this week at all: 9137 reaches."
        : captionFor(kind),
    }));

  return json(res, 200, {
    choices: [{
      finish_reason: "stop",
      message: {
        content: JSON.stringify({
          headline: "A week the offline provider wrote.",
          changed: ["The bench is talking to a stand-in, not a model."],
          steady: ["The request shape is the real one."],
          noticing: "You are testing the harness, not the writing.",
          cards,
          archetype: "The Regular",
        }),
      },
    }],
    usage: {
      prompt_tokens: 4000,
      completion_tokens: 700,
      completion_tokens_details: { reasoning_tokens: 300 },
      cost: 0.0021,
    },
  });
}

/** The card kinds the request actually asked for, read off its own schema. */
function cardKindsFrom(body) {
  const properties = body?.response_format?.json_schema?.schema?.properties;
  if (!properties?.cards) return [];
  const document = body?.messages?.find((m) => m.role === "user")?.content ?? "";
  const block = document.split("## Cards (write copy for exactly these)")[1] ?? "";
  return block.split("## Archetypes")[0]
    .split("\n")
    .map((line) => /^- (\w+):/.exec(line.trim())?.[1])
    .filter(Boolean);
}

function captionFor(kind) {
  switch (kind) {
    case "essay":
      return "The offline provider answered.\n- It filled every slot it was asked for.\n" +
             "- Nothing here was written by a model.\n- \"just for a second\", as they put it.";
    case "ownWords": return "just for a second";
    default: return "Deadpan caption from the stand-in.";
  }
}

function json(res, status, value) {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(value));
}

function send(res, status, message) {
  res.writeHead(status, { "Content-Type": "text/plain; charset=utf-8" });
  res.end(message);
}

server.listen(PORT, HOST, () => {
  console.log(`review bench: http://${HOST}:${PORT}/lab/`);
  console.log(`serving ${ROOT}`);
  console.log(`writable: prompt versions and lab/datasets/*.json`);
});
