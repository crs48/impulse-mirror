// The OpenRouter client (0057, TypeScript in 0058).
//
// The pure request shape lives in request.ts, which has no dependencies so the
// conformance runner can import it without an install. This module is the part
// that talks: the catalog, the ladder walk, the error surfacing, and the cost
// accounting.

import type { BenchError, CatalogModel, Usage, WeeklyReview } from "./types.ts";
import { CARD_KINDS } from "./types.ts";
import { BASE, ladder, requestBody } from "./request.ts";
import { CatalogSchema, CompletionSchema, WeeklyReviewSchema } from "./schemas.ts";

export class OpenRouterError extends Error {
  readonly benchError: BenchError;

  constructor(benchError: BenchError) {
    super(describe(benchError));
    this.name = "OpenRouterError";
    this.benchError = benchError;
  }

  /** 400/404 mean "this request shape, not this request" — relax and retry. */
  get isRoutingFailure(): boolean {
    const e = this.benchError;
    return e.kind === "truncated"
      || (e.kind === "upstream" && (e.status === 400 || e.status === 404));
  }

  /** Auth, payment: retrying any rung is pointless and the run should stop. */
  get isFatal(): boolean {
    const e = this.benchError;
    return e.kind === "upstream" && [401, 402, 403].includes(e.status);
  }

  get isRateLimited(): boolean {
    const e = this.benchError;
    return e.kind === "upstream" && e.status === 429;
  }
}

export function describe(error: BenchError): string {
  switch (error.kind) {
    case "upstream": return `upstream ${error.status}: ${error.detail}`;
    case "truncated": return "truncated: the model ran past its token budget";
    case "malformed": return `malformed response: ${error.sample}`;
    case "network": return `network: ${error.detail}`;
    case "budget": return "skipped: budget cap reached";
    case "aborted": return "stopped";
  }
}

/**
 * OpenRouter's top-level message is often just "Provider returned error"; the
 * provider's actual complaint hides in metadata.raw. Surface both, so a failed
 * card is diagnosable from the UI instead of reading as a schema failure.
 */
async function throwOnHTTPError(response: Response): Promise<void> {
  if (response.ok) return;
  const parts: string[] = [];
  try {
    const body = await response.clone().json() as {
      error?: { message?: string; metadata?: { raw?: string; provider_name?: string } };
    };
    const inner = body?.error;
    if (inner?.message) parts.push(inner.message);
    if (inner?.metadata?.provider_name) parts.push(`via ${inner.metadata.provider_name}`);
    if (inner?.metadata?.raw) parts.push(String(inner.metadata.raw).slice(0, 300));
  } catch {
    parts.push((await response.clone().text().catch(() => "")).slice(0, 300));
  }

  // OpenRouter asks callers to honour Retry-After on a 429 rather than guessing.
  const retryAfter = Number(response.headers.get("Retry-After"));
  throw new OpenRouterError({
    kind: "upstream",
    status: response.status,
    detail: parts.filter(Boolean).join(" · ") || `HTTP ${response.status}`,
    ...(Number.isFinite(retryAfter) && retryAfter > 0
      ? { retryAfterMs: retryAfter * 1000 }
      : {}),
  });
}

function headers(apiKey: string): Record<string, string> {
  return {
    Authorization: `Bearer ${apiKey}`,
    "Content-Type": "application/json",
    // Attribution headers OpenRouter shows on its dashboards. Harmless, useful,
    // and explicitly allowlisted by its CORS preflight.
    "HTTP-Referer": "https://crs48.github.io/attention-mirror/",
    "X-Title": "Attention Mirror Review Bench",
  };
}

/** One catalog row, with the per-token prices the bench uses for cost math. */
export async function fetchModels(
  apiKey: string,
  base: string = BASE,
): Promise<CatalogModel[]> {
  const response = await fetch(`${base}/models`, { headers: headers(apiKey) });
  await throwOnHTTPError(response);
  const parsed = CatalogSchema.safeParse(await response.json());
  if (!parsed.success) {
    throw new OpenRouterError({ kind: "malformed", sample: "catalog shape" });
  }
  return parsed.data.data.map((row) => ({
    id: row.id,
    name: row.name ?? row.id,
    promptPricePerToken: Number(row.pricing?.prompt ?? 0) || 0,
    completionPricePerToken: Number(row.pricing?.completion ?? 0) || 0,
    contextLength: row.context_length ?? null,
    supportsStructuredOutputs:
      (row.supported_parameters ?? []).includes("structured_outputs"),
  }));
}

export interface GenerateInput {
  apiKey: string;
  model: Pick<CatalogModel, "id" | "promptPricePerToken" | "completionPricePerToken">;
  system: string;
  document: string;
  deck: boolean;
  temperature: number;
  allowReasoning?: boolean;
  signal?: AbortSignal;
  base?: string;
  onRelax?: (rung: number) => void;
}

export interface Generation {
  review: WeeklyReview;
  usage: Usage;
  rawContent: string;
}

/**
 * One generation, walking the ladder. Throws OpenRouterError when every rung
 * fails; the caller decides whether that is fatal.
 */
export async function generate(input: GenerateInput): Promise<Generation> {
  const rungs = ladder(requestBody({
    model: input.model.id,
    system: input.system,
    document: input.document,
    deck: input.deck,
    temperature: input.temperature,
    allowReasoning: input.allowReasoning ?? true,
  }));

  let lastError = new OpenRouterError({ kind: "malformed", sample: "" });
  for (let i = 0; i < rungs.length; i++) {
    if (i > 0) input.onRelax?.(i);
    try {
      return await send(rungs[i] as Record<string, unknown>, input);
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

async function send(
  body: Record<string, unknown>,
  input: GenerateInput,
): Promise<Generation> {
  const started = performance.now();
  let response: Response;
  try {
    response = await fetch(`${input.base ?? BASE}/chat/completions`, {
      method: "POST",
      headers: headers(input.apiKey),
      body: JSON.stringify(body),
      ...(input.signal ? { signal: input.signal } : {}),
    });
  } catch (error) {
    if ((error as { name?: string })?.name === "AbortError") throw error;
    throw new OpenRouterError({
      kind: "network",
      detail: String((error as { message?: string })?.message ?? error),
    });
  }
  const latencyMs = Math.round(performance.now() - started);
  await throwOnHTTPError(response);

  const decoded = CompletionSchema.safeParse(await response.json());
  if (!decoded.success) {
    throw new OpenRouterError({ kind: "malformed", sample: "completion shape" });
  }
  const choice = decoded.data.choices[0];
  const content = choice?.message.content ?? "";
  const review = decodeReview(content);
  if (!review) {
    // A response cut off by max_tokens decodes as garbage JSON; name the real
    // problem so the card is diagnosable rather than reading as a schema fail.
    if (choice?.finish_reason === "length") {
      throw new OpenRouterError({ kind: "truncated" });
    }
    throw new OpenRouterError({ kind: "malformed", sample: content.slice(0, 300) });
  }

  const usage = decoded.data.usage;
  const promptTokens = usage?.prompt_tokens ?? 0;
  const completionTokens = usage?.completion_tokens ?? 0;
  const computed = promptTokens * input.model.promptPricePerToken
    + completionTokens * input.model.completionPricePerToken;

  return {
    review,
    rawContent: content,
    usage: {
      promptTokens,
      completionTokens,
      reasoningTokens: usage?.completion_tokens_details?.reasoning_tokens ?? null,
      costUSD: usage?.cost ?? computed,
      costWasReported: usage?.cost != null,
      latencyMs,
    },
  };
}

/**
 * Strict schema output should be bare JSON; tolerate a code fence anyway, since
 * a review lost to backticks helps nobody. Everything past the fence-stripping
 * is zod's problem now, including the up-to-3 caps and dropping a card whose
 * kind is outside the enum.
 */
export function decodeReview(content: string): WeeklyReview | null {
  let text = String(content ?? "").trim();
  if (text.startsWith("```")) {
    text = text.replaceAll("```json", "").replaceAll("```", "").trim();
  }
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return null;
  }
  // A card of an unknown kind drops rather than sinking the whole decode, which
  // is what the Swift does; zod would reject the array outright, so filter
  // first and let the schema validate what remains.
  if (raw && typeof raw === "object" && Array.isArray((raw as { cards?: unknown }).cards)) {
    const seen = new Set<string>();
    (raw as { cards: unknown[] }).cards =
      ((raw as { cards: unknown[] }).cards).filter((card) => {
        const kind = (card as { kind?: string })?.kind;
        if (!kind || seen.has(kind)) return false;
        seen.add(kind);
        return (CARD_KINDS as readonly string[]).includes(kind);
      });
  }
  const parsed = WeeklyReviewSchema.safeParse(raw);
  return parsed.success ? parsed.data : null;
}
