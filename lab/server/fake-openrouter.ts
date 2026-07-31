// The offline OpenRouter stand-in (0057, TypeScript in 0058).
//
// Reached by opening the bench with `?fake=1`. Same origin, so the page's CSP
// allows it without opening a hole for anywhere else.
//
// This exists for the same reason OpenRouterClient carries a DEBUG-only
// `-openRouterBaseURL` override (0056): the parts of the bench most worth
// testing — the queue, the ladder, the budget cap, the incomplete-deck verdict,
// the 429 backoff — are exactly the parts that cost money against the real
// thing, and several only fire on failures a real provider will not produce on
// demand.
//
// The failure mode is chosen by the model id, so one slate drives every branch.

import type { IncomingMessage, ServerResponse } from "node:http";

export const FAKE_MODELS: [string, number][] = [
  ["fake/good", 0.0000004],
  ["fake/incomplete", 0.0000004],
  ["fake/stray", 0.0000004],
  ["fake/rate-limited", 0.0000004],
  ["fake/broke", 0.0000004],
  ["fake/no-endpoint", 0.0000004],
  ["fake/slow", 0.000002],
];

interface SeenRequest {
  model: string;
  provider: Record<string, unknown> | null;
  reasoning: unknown;
}

const rateLimitHits = new Map<string, number>();
/** Every request the stand-in has seen, for inspection at /__fake/v1/received. */
const received: SeenRequest[] = [];

export async function handleFake(
  req: IncomingMessage,
  res: ServerResponse,
  path: string,
): Promise<void> {
  if (path.endsWith("/received")) {
    if (req.method === "DELETE") {
      received.length = 0;
      return json(res, 200, { cleared: true });
    }
    return json(res, 200, { requests: received });
  }

  if (path.endsWith("/models")) {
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

  if (!path.endsWith("/chat/completions")) {
    return json(res, 404, { error: { message: "no such fake route" } });
  }

  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  let body: Record<string, unknown> = {};
  try {
    body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch { /* an unparseable body is its own answer below */ }

  const model = String(body.model ?? "");
  const kinds = cardKindsFrom(body);

  // The privacy guardrail, enforced rather than trusted. Every rung of the
  // relaxation ladder must still carry zdr + data_collection: deny (0053); only
  // require_parameters may be given up. Refusing here means a regression shows
  // up the first time anyone runs the offline harness, instead of silently
  // shipping someone's reflections to an endpoint allowed to keep them.
  const provider = (body.provider ?? null) as Record<string, unknown> | null;
  received.push({ model, provider, reasoning: body.reasoning ?? null });
  if (provider?.zdr !== true || provider?.data_collection !== "deny") {
    return json(res, 400, {
      error: {
        message: "the bench sent a request without the zdr/data_collection "
          + `policy: ${JSON.stringify(provider)}`,
      },
    });
  }

  if (model === "fake/broke") {
    return json(res, 402, { error: { message: "Insufficient credits" } });
  }
  if (model === "fake/no-endpoint") {
    return json(res, 404, {
      error: { message: "No endpoints found matching your data policy" },
    });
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

/** The card kinds the request actually asked for, read off its own document. */
function cardKindsFrom(body: Record<string, unknown>): string[] {
  const messages = body.messages as { role: string; content: string }[] | undefined;
  const document = messages?.find((m) => m.role === "user")?.content ?? "";
  const block = document.split("## Cards (write copy for exactly these)")[1] ?? "";
  return (block.split("## Archetypes")[0] ?? "")
    .split("\n")
    .map((line) => /^- (\w+):/.exec(line.trim())?.[1])
    .filter((kind): kind is string => Boolean(kind));
}

function captionFor(kind: string): string {
  switch (kind) {
    case "essay":
      return "The offline provider answered.\n- It filled every slot it was asked for.\n"
        + "- Nothing here was written by a model.\n- \"just for a second\", as they put it.";
    case "ownWords": return "just for a second";
    default: return "Deadpan caption from the stand-in.";
  }
}

function json(res: ServerResponse, status: number, value: unknown): void {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(value));
}
