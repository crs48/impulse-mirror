import { init } from "@sentry/hono/node";

/// Sentry for the desk (0052 stream 1, server side).
///
/// **This module must be loaded before anything else** — see the `--import` flag
/// in package.json's `start`/`dev` scripts. Sentry's Node SDK instruments modules
/// as they load, so initialising it from inside index.ts would miss most of them.
/// That is also why the config lives here rather than beside the middleware:
/// `@sentry/hono/node`'s `sentry()` takes only `shouldHandleError`, unlike the
/// Cloudflare entry whose docs example passes the DSN inline.
///
/// **Inert without `SENTRY_DSN`**, matching the app and the site: a fresh clone, a
/// fork, and the test suite all send nothing.
///
/// The data rules below are the important part. The desk handles a **StoreKit JWS**
/// on `/v1/key` — a subscription proof, i.e. a credential — which `log.ts` already
/// goes out of its way to keep out of logs via `REDACT_PATHS`. Sentry's default
/// `httpBodies` collects *every* request and response body, so accepting the
/// defaults here would quietly undo that redaction and ship the JWS to a third
/// party. Every field below is set explicitly for that reason; none of them should
/// be relaxed without a very good answer to "what ends up in Sentry now?"
/// Exported so a test can assert the redaction actually bites — the same bet
/// `log.ts` makes by exporting `REDACT_PATHS`. A privacy property worth having is
/// a privacy property worth enforcing twice.
export const DATA_COLLECTION = {
      // No IP address and no user identity. The desk's only identifier is an
      // opaque Apple transaction id, and even that has no business in Sentry.
      userInfo: false,
      // NEVER. `/v1/key` bodies carry a StoreKit JWS; `/v1/contribute` bodies
      // carry the research tally. Neither belongs in an error report, and the
      // default would send both.
      httpBodies: [],
      // The desk sets and reads no cookies.
      cookies: false,
      // `x-internal-token` guards /internal/prune and `x-pilot-token` guards
      // /v1/pilot-key; both are real secrets. Sentry filters well-known
      // credential headers, but not custom ones, so deny them by name alongside
      // the usual suspects.
      httpHeaders: {
        request: {
          deny: ["authorization", "x-internal-token", "x-pilot-token", "cookie"],
        },
        response: true,
      },
  // No route takes query parameters; collecting them can only surprise us.
  urlQueryParams: false,
};

/// Belt and braces. `DATA_COLLECTION` is the documented contract, but this is the
/// same bet `CrashReporter.scrub` makes on the client: strip by *removing*, so a
/// future SDK default cannot widen what leaves the process. Exported for the test.
/// Structurally typed rather than importing Sentry's ErrorEvent, which the node
/// entry does not re-export. `beforeSend: scrub` is still checked against the real
/// signature at the `init` call below.
export function scrub<T extends ScrubbableEvent>(event: T): T {
  if (event.request) {
    delete event.request.data;
    delete event.request.cookies;
    delete event.request.query_string;
    delete event.request.headers;
  }
  delete event.user;
  delete event.server_name;
  return event;
}

interface ScrubbableEvent {
  request?: {
    data?: unknown;
    cookies?: unknown;
    query_string?: unknown;
    headers?: Record<string, string>;
  };
  user?: unknown;
  server_name?: string;
}

const dsn = process.env.SENTRY_DSN?.trim();

if (dsn) {
  init({
    dsn,
    // Mirrors the desk's own environment split so staging noise stays separate.
    environment:
      process.env.APPLE_ENVIRONMENT === "Production" ? "production" : "staging",
    release: process.env.RAILWAY_GIT_COMMIT_SHA ?? undefined,
    // Errors only — no performance tracing, same posture as the app and the site.
    tracesSampleRate: 0,
    dataCollection: DATA_COLLECTION,
    beforeSend: scrub,
  });
}
