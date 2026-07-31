// Where the bench sends its requests, and the rule about when a key may be used
// (0058).
//
// `?fake=1` points every request at the Vite plugin's offline stand-in. Same
// origin, so the CSP allows it; no key is needed and none is sent. Same idea as
// OpenRouterClient's DEBUG-only `-openRouterBaseURL` (0056): the behaviours
// most worth testing are the ones a real provider will not produce on demand.

export const OFFLINE =
  new URLSearchParams(location.search).get("fake") === "1";

export const API_BASE = OFFLINE
  ? `${location.origin}/__fake/v1`
  : "https://openrouter.ai/api/v1";

/**
 * True when this page is being served by the Vite DEV server.
 *
 * The dev server relaxes script-src for HMR, and that policy is what protects
 * the credential. So the rule is: real models run from the build
 * (`pnpm build && pnpm preview`), UI work happens here in offline mode. The
 * banner in KeyPanel enforces it rather than asking politely.
 */
export const IS_DEV_SERVER = import.meta.env.DEV;

/** A key may only be used against the strict-CSP build, or offline. */
export function keyIsUsable(hasKey: boolean): boolean {
  return !hasKey || OFFLINE || !IS_DEV_SERVER;
}
