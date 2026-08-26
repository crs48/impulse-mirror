/// OpenRouter provisioning API client (0043/0044). Under a management key, mints
/// per-install inference keys capped at pennies per week with an automatic
/// weekly reset — the once-a-week cadence enforced by OpenRouter's own metering.

/// Overridable only so `scripts/verify-weekly-review.sh` can point a real desk
/// at a fake provider (0056). Unset everywhere else, including production, where
/// the default is the only correct value.
const API = process.env.OPENROUTER_BASE_URL ?? "https://openrouter.ai/api/v1";
const BASE = `${API}/keys`;

/// A provisioning call that failed, carrying OpenRouter's status.
///
/// The status is the diagnosis: 401 is a bad or missing management key, 402/403
/// is an account problem (no balance, provisioning not enabled), 429 is their
/// rate limit. Without it every failure is an indistinguishable 500 and the
/// operator is left guessing — which is exactly where 0053's first live mint
/// left us.
///
/// `body` is kept for the log and never returned to a caller: it is the
/// provider's own text, and while it should not contain our management key,
/// "should not" is not a reason to hand it to a client.
export class OpenRouterError extends Error {
  constructor(
    readonly status: number,
    readonly operation: "createKey" | "deleteKey" | "complete",
    readonly body: string,
  ) {
    super(`openrouter ${operation} ${status}`);
    this.name = "OpenRouterError";
  }
}

export interface MintedKey {
  /// The usable inference key (sk-or-v1-…). Returned to the app once.
  key: string;
  /// Stable identifier for later delete/rotate; the raw key is never stored.
  hash: string;
  /// Where the key actually landed, read back from OpenRouter — **not** what we
  /// asked for. Only populated when a workspace was requested, because that is
  /// the only case where the two can disagree. `null` means the read-back
  /// failed, which is not the same as "the default workspace".
  workspaceId?: string | null;
}

export interface OpenRouterClient {
  createKey(opts: {
    name: string;
    limitUsd: number;
    /// When OpenRouter should stop honouring the key (0056). Optional so the
    /// entitlement path, whose keys live as long as the subscription, is
    /// unchanged; the pilot path always sets it.
    expiresAt?: Date;
  }): Promise<MintedKey>;
  deleteKey(hash: string): Promise<void>;
  /// One chat completion (WP4). The study generate route is the only caller:
  /// in v2 the DESK asks the model the section questions, so inference happens
  /// here rather than on the device. `key` is per call — an inference key
  /// (`STUDY_INFERENCE_KEY`), never the management key this client was built
  /// with, which OpenRouter refuses for inference.
  complete(opts: {
    key: string;
    model: string;
    messages: { role: "system" | "user"; content: string }[];
  }): Promise<{ content: string }>;
  /// The workspaces this management key can see, for the boot-time check that
  /// `OPENROUTER_WORKSPACE_ID` names a real one.
  workspaces(): Promise<{ id: string; name: string }[]>;
  /// Is the management key actually accepted? A cheap authenticated read, for
  /// the boot-time check — see `checkManagementKey` in index.ts.
  probe(): Promise<{ ok: boolean; status: number }>;
}

export function makeOpenRouterClient(
  managementKey: string,
  workspaceId?: string,
): OpenRouterClient {
  const headers = {
    authorization: `Bearer ${managementKey}`,
    "content-type": "application/json",
  };

  return {
    async createKey({ name, limitUsd, expiresAt }) {
      const res = await fetch(BASE, {
        method: "POST",
        headers,
        body: JSON.stringify({
          name,
          limit: limitUsd,
          // 0056 — the provider enforces this, which is the whole point: the key
          // dies on schedule even if this desk, its database, and its prune cron
          // are all down. Desk-enforced expiry is the weaker version of the same
          // idea and survives only as reconciliation (`pruneLapsed`).
          //
          // With a ten-day life `limit_reset` is vestigial — no pilot key lives
          // to see a reset — but it still applies to entitlement keys, which
          // pass no expiry at all.
          ...(expiresAt ? { expires_at: expiresAt.toISOString() } : {}),
          limit_reset: "weekly",
          // Omitted entirely when unset — sending `workspace_id: undefined`
          // would serialize away anyway, but being explicit documents that
          // absent means OpenRouter's default workspace, not "no workspace".
          ...(workspaceId ? { workspace_id: workspaceId } : {}),
        }),
      });
      if (!res.ok) {
        throw new OpenRouterError(res.status, "createKey", await res.text());
      }
      const body = (await res.json()) as { key: string; data: { hash: string } };
      const hash = body.data.hash;

      // Verify placement rather than trust it. `workspace_id` is accepted
      // silently — a request that never carried it produces a perfectly normal
      // 200 with the key sitting in the default workspace, which is exactly how
      // this went unnoticed the first time. One extra GET on a once-a-week
      // operation is a fair price for the log line saying where it went.
      let landedIn: string | null | undefined;
      if (workspaceId) {
        try {
          const check = await fetch(`${BASE}/${hash}`, { headers });
          const got = (await check.json()) as { data?: { workspace_id?: string } };
          landedIn = got.data?.workspace_id ?? null;
        } catch {
          landedIn = null;   // unknown, not "default"
        }
      }
      return { key: body.key, hash, workspaceId: landedIn };
    },

    async complete({ key, model, messages }) {
      const res = await fetch(`${API}/chat/completions`, {
        method: "POST",
        headers: {
          authorization: `Bearer ${key}`,
          "content-type": "application/json",
        },
        body: JSON.stringify({ model, messages }),
      });
      if (!res.ok) {
        throw new OpenRouterError(res.status, "complete", await res.text());
      }
      const body = (await res.json()) as {
        choices?: { message?: { content?: string } }[];
      };
      const content = body.choices?.[0]?.message?.content;
      if (typeof content !== "string") {
        // A 200 with no content is upstream's malformation, not ours; the
        // caller treats it like any other provider failure.
        throw new OpenRouterError(502, "complete", "no message content");
      }
      return { content };
    },

    async workspaces() {
      const res = await fetch(`${API}/workspaces?limit=100`, {
        headers,
      });
      if (!res.ok) throw new OpenRouterError(res.status, "createKey", await res.text());
      const body = (await res.json()) as { data?: { id: string; name: string }[] };
      return body.data ?? [];
    },

    /// One authenticated GET, listing nothing useful — the status is the whole
    /// point. Never throws: this runs at boot, and a desk that refuses to start
    /// because OpenRouter had a bad minute is worse than one that logs it.
    async probe() {
      try {
        const res = await fetch(`${BASE}?offset=0`, { headers });
        return { ok: res.ok, status: res.status };
      } catch {
        return { ok: false, status: 0 };   // 0 = could not reach them at all
      }
    },

    async deleteKey(hash) {
      const res = await fetch(`${BASE}/${hash}`, { method: "DELETE", headers });
      // 404 means it is already gone — the desired end state, not an error.
      if (!res.ok && res.status !== 404) {
        throw new OpenRouterError(res.status, "deleteKey", await res.text());
      }
    },
  };
}
