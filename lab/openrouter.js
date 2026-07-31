// Port of OpenRouterClient.swift (0057): the catalog, the request body, the
// relaxation ladder, and the cost accounting.
//
// The request body is under golden control (lab/goldens/request-body.json).
// The bench exists to answer "which model and which prompt", and that answer is
// only transferable if the request it was measured on is the request the app
// sends.

import { CARD_KINDS, ARCHETYPES } from "./composer.js";

export const BASE = "https://openrouter.ai/api/v1";

/**
 * The routing policy every review request carries (0053), copied verbatim and
 * deliberately NOT exposed as a setting.
 *
 * `data_collection: "deny"` excludes any endpoint that stores or trains on the
 * payload; `zdr: true` narrows to endpoints that retain nothing at all. The
 * digest is the most sensitive thing this project holds — app names, hours, and
 * the user's own reflections — and privacy.md tells people it goes straight to
 * the provider. A bench toggle that relaxed either flag would measure a routing
 * path the app can never take, and would ship someone's words to an endpoint
 * they did not choose. `require_parameters` is unrelated and pre-existing.
 */
export const PROVIDER_POLICY = Object.freeze({
  require_parameters: true,
  data_collection: "deny",
  zdr: true,
});

export const MAX_TOKENS = 8000;

/**
 * The four prose sections, plus the card slots in deck mode. Strict mode
 * requires every property listed in `required`. Deliberately NO `maxItems`:
 * Anthropic's structured-output dialect rejects it, so the up-to-3 cap lives in
 * the prompt and is enforced client-side in decodeReview.
 */
export function reviewSchema(deck) {
  const required = ["headline", "changed", "steady", "noticing"];
  const properties = {
    headline: { type: "string" },
    changed: { type: "array", items: { type: "string" } },
    steady: { type: "array", items: { type: "string" } },
    noticing: { type: "string" },
  };
  if (deck) {
    required.push("cards", "archetype");
    properties.cards = {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["kind", "title", "caption"],
        properties: {
          kind: { type: "string", enum: CARD_KINDS },
          title: { type: "string" },
          caption: { type: "string" },
        },
      },
    };
    properties.archetype = { type: "string", enum: ARCHETYPES };
  }
  return {
    type: "json_schema",
    json_schema: {
      name: "weekly_review",
      strict: true,
      schema: {
        type: "object",
        additionalProperties: false,
        required,
        properties,
      },
    },
  };
}

/** OpenRouterClient.requestBody, one for one. */
export function requestBody({ model, system, document, deck, temperature, allowReasoning }) {
  return {
    model,
    messages: [
      { role: "system", content: system },
      { role: "user", content: document },
    ],
    response_format: reviewSchema(deck),
    provider: { ...PROVIDER_POLICY },
    // The cap funds two things at once (0045/0046): the answer JSON and the
    // thinking budget, which OpenRouter derives FROM max_tokens (medium effort
    // is roughly half). A ceiling, not a target: only generated tokens bill.
    max_tokens: MAX_TOKENS,
    temperature,
    usage: { include: true },
    reasoning: allowReasoning ? { effort: "medium" } : { enabled: false },
  };
}

/**
 * The relaxation ladder. `require_parameters` makes every sent field a hard
 * routing constraint, and the catalog's supported_parameters is a UNION across
 * a model's providers, so demanding structured outputs AND reasoning control
 * can empty the endpoint set (404 "No endpoints found"). Relax stepwise, always
 * keeping the strict schema.
 *
 * The last rung drops `require_parameters` ONLY — never the whole provider
 * object, which also carries the privacy pair. A week that falls through the
 * ladder is an acceptable outcome; a retained reflection is not.
 */
export function ladder(body) {
  const rungs = [body];
  if (body.reasoning?.effort) {
    rungs.push({ ...body, reasoning: { enabled: false } });
  }
  const keyless = { ...rungs[rungs.length - 1] };
  delete keyless.reasoning;
  rungs.push(keyless);

  const loose = { ...PROVIDER_POLICY };
  delete loose.require_parameters;
  rungs.push({ ...keyless, provider: loose });
  return rungs;
}

// MARK: - Errors

export class OpenRouterError extends Error {
  constructor(kind, { status = null, detail = null } = {}) {
    super(detail ? `${kind}: ${detail}` : kind);
    this.kind = kind;          // "upstream" | "truncated" | "malformed" | "network"
    this.status = status;
    this.detail = detail;
  }
  /** 400/404 mean "this request shape, not this request" — relax and retry. */
  get isRoutingFailure() {
    return this.kind === "truncated" ||
      (this.kind === "upstream" && (this.status === 400 || this.status === 404));
  }
  /** Auth, payment: retrying any rung is pointless and the run should stop. */
  get isFatal() {
    return this.kind === "upstream" && [401, 402, 403].includes(this.status);
  }
}

/**
 * OpenRouter's top-level message is often just "Provider returned error"; the
 * provider's actual complaint hides in metadata.raw. Surface both, so a failed
 * card is diagnosable from the UI instead of reading as a schema failure.
 */
async function throwOnHTTPError(response) {
  if (response.ok) return;
  let parts = [];
  try {
    const body = await response.clone().json();
    const inner = body?.error;
    if (inner?.message) parts.push(inner.message);
    if (inner?.metadata?.provider_name) parts.push(`via ${inner.metadata.provider_name}`);
    if (inner?.metadata?.raw) parts.push(String(inner.metadata.raw).slice(0, 300));
  } catch {
    parts.push((await response.clone().text().catch(() => "")).slice(0, 300));
  }
  const error = new OpenRouterError("upstream", {
    status: response.status,
    detail: parts.filter(Boolean).join(" · ") || `HTTP ${response.status}`,
  });
  // OpenRouter asks callers to honour Retry-After on a 429 rather than guessing.
  const retryAfter = Number(response.headers.get("Retry-After"));
  if (Number.isFinite(retryAfter) && retryAfter > 0) error.retryAfterMs = retryAfter * 1000;
  throw error;
}

function headers(apiKey) {
  return {
    Authorization: `Bearer ${apiKey}`,
    "Content-Type": "application/json",
    // Attribution headers OpenRouter shows on its dashboards. Harmless, useful,
    // and explicitly allowlisted by its CORS preflight.
    "HTTP-Referer": "https://crs48.github.io/attention-mirror/",
    "X-Title": "Attention Mirror Review Bench",
  };
}

// MARK: - Catalog

/** One catalog row, with the per-token prices the bench uses for cost math. */
export async function fetchModels(apiKey, base = BASE) {
  const response = await fetch(`${base}/models`, { headers: headers(apiKey) });
  await throwOnHTTPError(response);
  const { data } = await response.json();
  return data.map((row) => ({
    id: row.id,
    name: row.name ?? row.id,
    promptPricePerToken: Number(row.pricing?.prompt ?? 0) || 0,
    completionPricePerToken: Number(row.pricing?.completion ?? 0) || 0,
    contextLength: row.context_length ?? null,
    supportsStructuredOutputs:
      (row.supported_parameters ?? []).includes("structured_outputs"),
  }));
}

// MARK: - Generation

/**
 * One generation, walking the ladder. Returns the decoded review plus the usage
 * accounting; throws OpenRouterError when every rung fails.
 */
export async function generate({
  apiKey, model, system, document, deck, temperature, allowReasoning = true,
  signal, base = BASE, onRelax = () => {},
}) {
  const rungs = ladder(requestBody({
    model: model.id, system, document, deck, temperature, allowReasoning,
  }));

  let lastError = new OpenRouterError("malformed");
  for (let i = 0; i < rungs.length; i++) {
    if (i > 0) onRelax(i);
    try {
      return await send(rungs[i], { apiKey, model, signal, base });
    } catch (error) {
      if (error instanceof OpenRouterError && error.isRoutingFailure) {
        lastError = error;
        continue;
      }
      throw error;
    }
  }
  throw lastError;
}

async function send(body, { apiKey, model, signal, base }) {
  const started = performance.now();
  let response;
  try {
    response = await fetch(`${base}/chat/completions`, {
      method: "POST",
      headers: headers(apiKey),
      body: JSON.stringify(body),
      signal,
    });
  } catch (error) {
    if (error?.name === "AbortError") throw error;
    throw new OpenRouterError("network", { detail: String(error?.message ?? error) });
  }
  const latencyMs = Math.round(performance.now() - started);
  await throwOnHTTPError(response);

  const decoded = await response.json();
  const choice = decoded.choices?.[0];
  const review = decodeReview(choice?.message?.content ?? "");
  if (!review) {
    // A response cut off by max_tokens decodes as garbage JSON; name the real
    // problem so the card is diagnosable rather than reading as a schema fail.
    if (choice?.finish_reason === "length") throw new OpenRouterError("truncated");
    throw new OpenRouterError("malformed", {
      detail: String(choice?.message?.content ?? "").slice(0, 300),
    });
  }

  const usage = decoded.usage ?? {};
  const promptTokens = usage.prompt_tokens ?? 0;
  const completionTokens = usage.completion_tokens ?? 0;
  const computed = promptTokens * model.promptPricePerToken
                 + completionTokens * model.completionPricePerToken;
  return {
    review,
    promptTokens,
    completionTokens,
    reasoningTokens: usage.completion_tokens_details?.reasoning_tokens ?? null,
    costUSD: usage.cost ?? computed,
    costWasReported: usage.cost != null,
    latencyMs,
    rawContent: choice?.message?.content ?? "",
  };
}

/**
 * Strict schema output should be bare JSON; tolerate a code fence anyway, since
 * a review lost to backticks helps nobody.
 */
export function decodeReview(content) {
  let text = String(content ?? "").trim();
  if (text.startsWith("```")) {
    text = text.replaceAll("```json", "").replaceAll("```", "").trim();
  }
  let review;
  try {
    review = JSON.parse(text);
  } catch {
    return null;
  }
  if (typeof review !== "object" || review === null) return null;
  if (typeof review.headline !== "string" || typeof review.noticing !== "string") {
    return null;
  }
  // The up-to-3 section cap, enforced here because the schema can't carry
  // maxItems everywhere (Anthropic's dialect rejects it).
  review.changed = (review.changed ?? []).slice(0, 3);
  review.steady = (review.steady ?? []).slice(0, 3);
  // One slot per kind at most; duplicates keep the first, and a kind outside
  // the enum drops.
  if (Array.isArray(review.cards)) {
    const seen = new Set();
    review.cards = review.cards.filter((card) => {
      if (!CARD_KINDS.includes(card?.kind) || seen.has(card.kind)) return false;
      seen.add(card.kind);
      return true;
    });
  }
  return review;
}

/** The five prose fields, joined for linting and word counts. */
export function allText(review) {
  return [review.headline, ...(review.changed ?? []), ...(review.steady ?? []),
          review.noticing]
    .filter((s) => typeof s === "string" && s.length > 0)
    .join(" ");
}
