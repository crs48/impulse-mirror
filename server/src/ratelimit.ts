/// A fixed-window, in-memory rate limiter for the corpus ingest route (0052).
///
/// The awkward part, stated honestly: rate limiting needs to distinguish callers,
/// and the only handle available is the client IP — which the corpus is otherwise
/// at pains never to see. The compromise is that the IP is **hashed with a
/// per-process random salt and never logged, never persisted, and thrown away
/// when the window rolls**. The salt is regenerated on every boot, so buckets
/// cannot be correlated across restarts, and there is no way to walk backwards
/// from a bucket key to an address.
///
/// This is deliberately not Redis-backed: a durable store of per-IP counters would
/// be exactly the identifier-shaped thing we refused. A per-instance limiter is
/// weaker and that is an accepted trade — the real defences against a poisoned
/// corpus are the CHECK constraints and the k-anonymity publish gate.
import { createHash, randomBytes } from "node:crypto";

export interface RateLimitOptions {
  /// Requests permitted per window, per caller.
  limit: number;
  /// Window length in milliseconds.
  windowMs: number;
  /// Injectable for tests.
  now?: () => number;
}

export type RateLimiter = ReturnType<typeof makeRateLimiter>;

export function makeRateLimiter({ limit, windowMs, now = Date.now }: RateLimitOptions) {
  // Regenerated per process: buckets never survive a restart in a linkable form.
  const salt = randomBytes(32);
  let windowStart = now();
  let counts = new Map<string, number>();

  function bucket(ip: string): string {
    return createHash("sha256").update(salt).update(ip).digest("base64url").slice(0, 16);
  }

  return {
    /// True when the request may proceed. Rolls the window lazily — no timers, so
    /// nothing keeps the process awake and nothing accumulates while idle.
    allow(ip: string | undefined): boolean {
      const t = now();
      if (t - windowStart >= windowMs) {
        windowStart = t;
        counts = new Map();
      }
      // A request with no discernible address is counted under one shared bucket
      // rather than waved through.
      const key = bucket(ip ?? "unknown");
      const n = (counts.get(key) ?? 0) + 1;
      counts.set(key, n);
      return n <= limit;
    },

    /// Number of distinct buckets seen in the current window — a flood signal
    /// that carries no addresses.
    get size(): number {
      return counts.size;
    },
  };
}
