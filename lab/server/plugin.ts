// The bench's dev server, as a Vite plugin (0058).
//
// Vite's root is lab/, but the bench's best property is that it reads the
// REPO's prompts and fixtures live off disk — edit
// review-prompt-v11.txt in your editor, reload, run. This middleware is what
// keeps that true, and it is installed in BOTH the dev server and the preview
// server so the two behave identically. Preview matters most: it serves the
// strict-CSP build, which is the only place a real key is ever used.
//
// Three jobs, all inherited from 0057's serve.mjs:
//
//   GET  /ImpulseMirror/...  read repo files (prompts, fixtures)
//   PUT  /ImpulseMirror/Review/Prompts/review-prompt-vN.txt   save a draft
//   PUT  /lab/datasets/<name>.json                              save a dataset
//   *    /__fake/v1/...        the offline OpenRouter stand-in
//
// Everything is bound to localhost by Vite's own defaults. There is no auth
// here, and the write endpoints are a hazard on a shared network.

import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import type { IncomingMessage, ServerResponse } from "node:http";
import type { Plugin } from "vite";

import { handleFake } from "./fake-openrouter.ts";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

/** The only paths a browser may write to, as full-match patterns. */
const WRITABLE = [
  /^ImpulseMirror\/Review\/Prompts\/review-prompt-v\d{1,3}\.txt$/,
  /^lab\/datasets\/[A-Za-z0-9._-]{1,64}\.json$/,
];

/** The only directories it may read. Everything else is Vite's business.
 * Packs/ joined for the pack preview page (WP1): packs, taxonomy, and week
 * fixtures are read live so editing a pack and reloading is the whole loop. */
const READABLE = [/^ImpulseMirror\/Review\/(Prompts|Fixtures)\//, /^Packs\//];

const TYPES: Record<string, string> = {
  ".json": "application/json; charset=utf-8",
  ".txt": "text/plain; charset=utf-8",
  ".md": "text/plain; charset=utf-8",
};

/** Resolve a URL path to a repo-relative path, refusing anything that escapes. */
function resolve(urlPath: string): string | null {
  const decoded = decodeURIComponent((urlPath.split("?")[0] ?? ""));
  const rel = normalize(decoded).replace(/^(\.\.(\/|\\|$))+/, "").replace(/^\/+/, "");
  if (rel.includes("..")) return null;
  return rel;
}

function send(res: ServerResponse, status: number, message: string): void {
  res.writeHead(status, { "Content-Type": "text/plain; charset=utf-8" });
  res.end(message);
}

async function handlePut(
  req: IncomingMessage,
  res: ServerResponse,
  rel: string,
): Promise<void> {
  if (!WRITABLE.some((pattern) => pattern.test(rel))) {
    return send(res, 403,
      `refusing to write ${rel}. The bench may only write prompt versions and `
      + `lab/datasets/*.json.`);
  }
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    size += (chunk as Buffer).length;
    if (size > 2_000_000) return send(res, 413, "too large");
    chunks.push(chunk as Buffer);
  }
  try {
    const full = join(ROOT, rel);
    await mkdir(dirname(full), { recursive: true });
    await writeFile(full, Buffer.concat(chunks));
    console.log(`[bench] wrote ${rel}`);
    send(res, 200, `wrote ${rel}`);
  } catch (error) {
    send(res, 500, String((error as { message?: string })?.message ?? error));
  }
}

type Middleware = (
  req: IncomingMessage,
  res: ServerResponse,
  next: (err?: unknown) => void,
) => void;

const middleware: Middleware = (req, res, next) => {
  void (async () => {
    const rel = resolve(req.url ?? "/");
    if (rel === null) return send(res, 400, "bad path");

    if (rel.startsWith("__fake/v1/")) return handleFake(req, res, rel);
    if (req.method === "PUT") return handlePut(req, res, rel);

    if (req.method === "GET" && READABLE.some((p) => p.test(rel))) {
      try {
        const body = await readFile(join(ROOT, rel));
        res.writeHead(200, {
          "Content-Type": TYPES[extname(rel)] ?? "application/octet-stream",
          // The bench reads live files; a cached prompt is the one bug that
          // would waste the most time.
          "Cache-Control": "no-store",
        });
        res.end(body);
      } catch {
        send(res, 404, `not found: ${rel}`);
      }
      return;
    }

    next();
  })();
};

export function benchServer(): Plugin {
  return {
    name: "bench-server",
    configureServer(server) {
      server.middlewares.use(middleware);
    },
    configurePreviewServer(server) {
      server.middlewares.use(middleware);
    },
  };
}
