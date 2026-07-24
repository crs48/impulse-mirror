/// OpenRouter provisioning API client (0043/0044). Under a management key, mints
/// per-install inference keys capped at pennies per week with an automatic
/// weekly reset — the once-a-week cadence enforced by OpenRouter's own metering.

const BASE = "https://openrouter.ai/api/v1/keys";

export interface MintedKey {
  /// The usable inference key (sk-or-v1-…). Returned to the app once.
  key: string;
  /// Stable identifier for later delete/rotate; the raw key is never stored.
  hash: string;
}

export interface OpenRouterClient {
  createKey(opts: { name: string; limitUsd: number }): Promise<MintedKey>;
  deleteKey(hash: string): Promise<void>;
}

export function makeOpenRouterClient(managementKey: string): OpenRouterClient {
  const headers = {
    authorization: `Bearer ${managementKey}`,
    "content-type": "application/json",
  };

  return {
    async createKey({ name, limitUsd }) {
      const res = await fetch(BASE, {
        method: "POST",
        headers,
        body: JSON.stringify({ name, limit: limitUsd, limit_reset: "weekly" }),
      });
      if (!res.ok) {
        throw new Error(`openrouter createKey ${res.status}: ${await res.text()}`);
      }
      const body = (await res.json()) as { key: string; data: { hash: string } };
      return { key: body.key, hash: body.data.hash };
    },

    async deleteKey(hash) {
      const res = await fetch(`${BASE}/${hash}`, { method: "DELETE", headers });
      // 404 means it is already gone — the desired end state, not an error.
      if (!res.ok && res.status !== 404) {
        throw new Error(`openrouter deleteKey ${res.status}: ${await res.text()}`);
      }
    },
  };
}
