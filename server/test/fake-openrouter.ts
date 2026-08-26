/// A stand-in for OpenRouter, for the full-stack harness (0056).
///
/// Speaks the two halves of the protocol the desk and the app actually use: the
/// provisioning API (`/api/v1/keys`) that the desk mints against, and the
/// inference API (`/api/v1/chat/completions`) that the *device* calls directly
/// with the minted key. Both live here because the point of the harness is to
/// run one loop end to end, and the loop crosses both.
///
/// It honours `expires_at`, which is the whole reason it exists rather than a
/// pair of mocks: the property 0056 turns on is that an expired key stops
/// working, and no mock inside either test suite can attest to a key being
/// rejected by the thing that issued it.
///
/// Deliberately dependency-free and deliberately not a vitest fixture — the
/// verify script boots it as a process alongside a real desk and a real Postgres.
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";

interface MintedKey {
  key: string;
  hash: string;
  name: string;
  limit: number;
  expiresAt: Date | null;
  workspaceId?: string;
  /// Set by `/__control/revoke`, to exercise the app's invalidate-on-401 path.
  revoked: boolean;
}

const keys = new Map<string, MintedKey>();
let minted = 0;
/// Test-controlled clock offset in ms, driven by `/__control/advance`. The
/// harness needs to see day 8 without waiting a week, and the expiry check is
/// the only thing that reads it.
let clockSkewMs = 0;
/// Set by `/__control/fail`, so the harness can drive the failure path.
let failInference: number | null = null;
/// Set by `/__control/complete` (WP4): the next chat completions return THIS
/// content instead of the canned v1 review — which is how the study tests
/// hand the fake a section-question answer to validate. Null means the
/// canned review, exactly as before.
let chatContent: string | null = null;

const now = () => new Date(Date.now() + clockSkewMs);

/// A canned review that satisfies the app's schema, including one card per
/// manifest slot — an incomplete deck is a failed generation since 0056, so a
/// fake that returned bare prose would test the failure path by accident.
function cannedReview() {
  const slots = ["essay", "topApp", "clock", "ownWords", "archetype"];
  return JSON.stringify({
    headline: "A week the harness wrote.",
    changed: ["Instagram: more than last week."],
    steady: ["YouTube: about the same."],
    noticing: "Your reaches cluster in the evening.",
    archetype: "The Skimmer",
    cards: slots.map((kind) => ({
      kind,
      title: `Fake ${kind}`,
      caption: `A caption the fake provider wrote for ${kind}.`,
    })),
  });
}

function json(res: ServerResponse, status: number, body: unknown) {
  const payload = JSON.stringify(body);
  res.writeHead(status, { "content-type": "application/json" });
  res.end(payload);
}

async function readBody(req: IncomingMessage): Promise<any> {
  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  if (chunks.length === 0) return {};
  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch {
    return {};
  }
}

const server = createServer(async (req, res) => {
  const url = new URL(req.url ?? "/", "http://localhost");
  const path = url.pathname;

  // --- Harness control plane. Not part of OpenRouter's API; prefixed so it can
  // never be confused for one, and only ever reachable on localhost.
  if (path === "/__control/advance") {
    const { days } = await readBody(req);
    clockSkewMs += Number(days ?? 0) * 86_400_000;
    return json(res, 200, { clockSkewMs });
  }
  if (path === "/__control/revoke") {
    for (const key of keys.values()) key.revoked = true;
    return json(res, 200, { revoked: keys.size });
  }
  if (path === "/__control/fail") {
    const { status } = await readBody(req);
    failInference = status === null ? null : Number(status ?? 503);
    return json(res, 200, { failInference });
  }
  if (path === "/__control/complete") {
    const { content } = await readBody(req);
    chatContent = typeof content === "string" ? content : null;
    return json(res, 200, { set: chatContent != null });
  }
  if (path === "/__control/state") {
    return json(res, 200, {
      minted,
      keys: [...keys.values()].map((k) => ({
        name: k.name,
        limit: k.limit,
        expiresAt: k.expiresAt?.toISOString() ?? null,
        revoked: k.revoked,
        expired: k.expiresAt != null && k.expiresAt <= now(),
      })),
    });
  }

  // --- Provisioning (the desk's half)
  if (path === "/api/v1/keys" && req.method === "POST") {
    const body = await readBody(req);
    minted += 1;
    const hash = `hash-${minted}`;
    keys.set(hash, {
      key: `sk-test-${minted}`,
      hash,
      name: String(body.name ?? ""),
      limit: Number(body.limit ?? 0),
      expiresAt: body.expires_at ? new Date(body.expires_at) : null,
      workspaceId: body.workspace_id,
      revoked: false,
    });
    return json(res, 200, { key: `sk-test-${minted}`, data: { hash } });
  }
  if (path.startsWith("/api/v1/keys/") && req.method === "GET") {
    const key = keys.get(path.split("/").pop()!);
    if (!key) return json(res, 404, { error: "not_found" });
    return json(res, 200, { data: { workspace_id: key.workspaceId ?? null } });
  }
  if (path.startsWith("/api/v1/keys/") && req.method === "DELETE") {
    keys.delete(path.split("/").pop()!);
    return json(res, 200, {});
  }
  if (path === "/api/v1/keys" && req.method === "GET") {
    return json(res, 200, { data: [] });     // the boot-time management probe
  }
  if (path === "/api/v1/workspaces") {
    return json(res, 200, { data: [] });
  }

  // --- Inference (the device's half)
  if (path === "/api/v1/chat/completions" && req.method === "POST") {
    await readBody(req);
    const presented = (req.headers.authorization ?? "").replace(/^Bearer\s+/i, "");
    const key = [...keys.values()].find((k) => k.key === presented);

    // The assertions this fake exists to make possible: an unknown key, a
    // revoked key, and an EXPIRED key all 401 — which is what should send the
    // app down its invalidate-and-re-provision path.
    if (!key || key.revoked) return json(res, 401, { error: { message: "no such key" } });
    if (key.expiresAt != null && key.expiresAt <= now()) {
      return json(res, 401, { error: { message: "key expired" } });
    }
    if (failInference != null) {
      return json(res, failInference, { error: { message: "harness-induced failure" } });
    }

    return json(res, 200, {
      id: "gen-1",
      model: "fake/model",
      choices: [{ message: { content: chatContent ?? cannedReview() },
                  finish_reason: "stop" }],
      usage: { prompt_tokens: 10, completion_tokens: 20 },
    });
  }

  // Model catalog, for the lab paths that ask.
  if (path === "/api/v1/models") {
    return json(res, 200, {
      data: [{
        id: "fake/model",
        name: "fake/model",
        pricing: { prompt: "0", completion: "0" },
        supported_parameters: ["structured_outputs", "response_format"],
      }],
    });
  }

  json(res, 404, { error: "not_found" });
});

const port = Number(process.env.PORT ?? 4545);
server.listen(port, () => {
  console.log(`fake-openrouter listening on :${port}`);
});

/// Exported for the vitest suite (WP4), which imports this module with
/// `PORT=0` and reads the ephemeral port off `server.address()`. The shell
/// harness keeps running this file as a process, exactly as before.
export { server };
