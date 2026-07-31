// The wire request, ported from OpenRouterClient.swift (0057, TS in 0058).
//
// Split out of openrouter.ts on purpose: this module has NO dependencies, not
// even zod, so `node tools/conformance.ts` can import it with nothing
// installed. The request body is under golden control
// (lab/goldens/request-body.json), and the check that proves it must not need
// a package manager to run.

import type { CardManifestEntry } from "./types.ts";
import { ARCHETYPES, CARD_KINDS } from "./types.ts";

export const BASE = "https://openrouter.ai/api/v1";
export const MAX_TOKENS = 8000;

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
 * they did not choose.
 *
 * Experiment mode (0058) can change composer gates and lint caps. It cannot
 * change these. There is no code path anywhere in the bench that emits a body
 * without them except the last rung of the ladder, which drops
 * `require_parameters` and nothing else.
 */
export const PROVIDER_POLICY = Object.freeze({
  require_parameters: true,
  data_collection: "deny",
  zdr: true,
});

/**
 * The four prose sections, plus the card slots in deck mode. Strict mode
 * requires every property listed in `required`. Deliberately NO `maxItems`:
 * Anthropic's structured-output dialect rejects it, so the up-to-3 cap lives in
 * the prompt and is enforced client-side when decoding.
 */
export function reviewSchema(deck: boolean): Record<string, unknown> {
  const required = ["headline", "changed", "steady", "noticing"];
  const properties: Record<string, unknown> = {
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
          kind: { type: "string", enum: [...CARD_KINDS] },
          title: { type: "string" },
          caption: { type: "string" },
        },
      },
    };
    properties.archetype = { type: "string", enum: [...ARCHETYPES] };
  }
  return {
    type: "json_schema",
    json_schema: {
      name: "weekly_review",
      strict: true,
      schema: { type: "object", additionalProperties: false, required, properties },
    },
  };
}

export interface RequestBodyInput {
  model: string;
  system: string;
  document: string;
  deck: boolean;
  temperature: number;
  allowReasoning: boolean;
}

/** OpenRouterClient.requestBody, one for one. */
export function requestBody(input: RequestBodyInput): Record<string, unknown> {
  return {
    model: input.model,
    messages: [
      { role: "system", content: input.system },
      { role: "user", content: input.document },
    ],
    response_format: reviewSchema(input.deck),
    provider: { ...PROVIDER_POLICY },
    // The cap funds two things at once (0045/0046): the answer JSON and the
    // thinking budget, which OpenRouter derives FROM max_tokens (medium effort
    // is roughly half). A ceiling, not a target: only generated tokens bill.
    max_tokens: MAX_TOKENS,
    temperature: input.temperature,
    usage: { include: true },
    reasoning: input.allowReasoning ? { effort: "medium" } : { enabled: false },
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
export function ladder(body: Record<string, unknown>): Record<string, unknown>[] {
  const rungs: Record<string, unknown>[] = [body];
  const reasoning = body.reasoning as { effort?: string } | undefined;
  if (reasoning?.effort) {
    rungs.push({ ...body, reasoning: { enabled: false } });
  }
  const keyless = { ...rungs[rungs.length - 1] };
  delete keyless.reasoning;
  rungs.push(keyless);

  const loose: Record<string, unknown> = { ...PROVIDER_POLICY };
  delete loose.require_parameters;
  rungs.push({ ...keyless, provider: loose });
  return rungs;
}

/** Deck mode is "a manifest was supplied", the same test the Swift makes. */
export function isDeckMode(manifest: CardManifestEntry[] | null): boolean {
  return manifest !== null && manifest.length > 0;
}
