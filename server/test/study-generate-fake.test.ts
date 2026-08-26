import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { once } from "node:events";
import type { AddressInfo } from "node:net";
import type { JWSTransactionDecodedPayload } from "@apple/app-store-server-library";
import type { Deps } from "../src/desk.js";
import type { Env } from "../src/env.js";

/// The generate path against the REAL fake provider (WP4): the desk's
/// `complete()` speaks actual HTTP to `fake-openrouter.ts`, presenting a key
/// that fake itself minted — so the bearer check is made by the thing that
/// issued the credential, which is the property no in-suite mock can attest
/// to (the same reason the fake exists at all, per its own header).
///
/// Everything here is dynamically imported AFTER the fake has bound its
/// ephemeral port, because `openrouter.ts` reads `OPENROUTER_BASE_URL` at
/// module scope. Vitest's per-file process isolation keeps that env write
/// from leaking into the other suites.

const RID = "00000000-0000-4000-8a00-000000000001";
const FIRST = "com.impulsemirror.app.study.first";

let baseControl: string;
let server: import("node:http").Server;
let generateStudy: typeof import("../src/study.js").generateStudy;
let provisionStudy: typeof import("../src/study.js").provisionStudy;
let studyQuestionRequest: typeof import("../src/contracts/study.js").studyQuestionRequest;
let deps: Deps;
let rows: Map<string, { credit: string }>;

beforeAll(async () => {
  process.env.PORT = "0";
  ({ server } = await import("./fake-openrouter.js"));
  if (!server.listening) await once(server, "listening");
  const port = (server.address() as AddressInfo).port;
  baseControl = `http://localhost:${port}`;
  process.env.OPENROUTER_BASE_URL = `${baseControl}/api/v1`;

  const { makeOpenRouterClient } = await import("../src/openrouter.js");
  ({ generateStudy, provisionStudy } = await import("../src/study.js"));
  ({ studyQuestionRequest } = await import("../src/contracts/study.js"));

  const openrouter = makeOpenRouterClient("sk-or-mgmt");
  // The fake validates inference bearers against keys IT minted; mint the
  // study inference key the same way the operator would.
  const minted = await openrouter.createKey({ name: "study-inference", limitUsd: 1 });

  const env = {
    DATABASE_URL: "postgres://x/y",
    OPENROUTER_MANAGEMENT_KEY: "sk-or-mgmt",
    APPLE_ENVIRONMENT: "Sandbox",
    BUNDLE_ID: "com.impulsemirror.app",
    PRODUCT_IDS: ["com.impulsemirror.app.pro.monthly"],
    STUDY_PRODUCT_IDS: [FIRST],
    STUDY_INFERENCE_KEY: minted.key,
    REVIEW_MODEL: "fake/model",
    REVIEW_MODEL_FALLBACKS: [],
    PROMPT_VERSION: "v5",
    WEEKLY_LIMIT_USD: 0.05,
    INTERNAL_TOKEN: "tok",
    ISSUANCE_ALERT_THRESHOLD: 200,
    PORT: 3000,
    PILOT_MODE: false,
    PILOT_DAILY_CAP: 300,
  } as Env;

  const stored = new Map<string, {
    transactionId: string; productId: string; tier: string;
    credit: string; generations: number;
  }>();
  rows = stored as unknown as Map<string, { credit: string }>;
  const ledger = {
    findStudy: async (id: string) => stored.get(id) ?? null,
    insertStudy: async (row: {
      transactionId: string; productId: string; tier: string; credit: string;
    }) => {
      if (!stored.has(row.transactionId)) {
        stored.set(row.transactionId, { ...row, generations: 0 });
      }
      return stored.get(row.transactionId)!;
    },
    findStudyByCredit: async (credit: string) =>
      [...stored.values()].find((r) => r.credit === credit) ?? null,
    bumpStudyGenerations: async (id: string) => {
      const row = stored.get(id);
      if (!row) return 0;
      row.generations += 1;
      return row.generations;
    },
  } as unknown as Deps["ledger"];

  deps = {
    apple: {
      verify: async () =>
        ({ transactionId: "txn-fake-1", originalTransactionId: "txn-fake-1",
           productId: FIRST, type: "Consumable" }) as JWSTransactionDecodedPayload,
      verifyNotification: async () => null,
    },
    openrouter,
    ledger,
    env,
  };
});

afterAll(async () => {
  // Put the fake back the way the shell harness expects it, then close.
  await fetch(`${baseControl}/__control/complete`, {
    method: "POST",
    body: JSON.stringify({ content: null }),
  }).catch(() => {});
  server?.close();
  delete process.env.OPENROUTER_BASE_URL;
});

async function setModelContent(content: string) {
  await fetch(`${baseControl}/__control/complete`, {
    method: "POST",
    body: JSON.stringify({ content }),
  });
}

describe("generate against the fake provider", () => {
  it("returns only the validated answers from a mixed model reply", async () => {
    const provisioned = await provisionStudy(deps, "jws");
    expect(provisioned.ok).toBe(true);
    if (!provisioned.ok) return;

    const validClassify = {
      kind: "classify",
      assignments: [{ reflection_id: RID, cluster_id: "gap" }],
    };
    const hostileQuotes = {
      kind: "quotes",
      top: [RID, RID, RID, RID],   // one over the contract's three
      per_cluster: {},
    };
    await setModelContent(JSON.stringify({ answers: [validClassify, hostileQuotes] }));

    const request = studyQuestionRequest.parse({
      schema: 1,
      family: "social_feed",
      questions: [
        { kind: "classify", reflections: [{ id: RID, text: "kettle's on" }] },
        { kind: "quotes", reflections: [{ id: RID, text: "kettle's on" }] },
      ],
    });
    const res = await generateStudy(deps, provisioned.credit, request);

    expect(res.ok).toBe(true);
    if (!res.ok) return;
    expect(res.answers.map((a) => a.kind)).toEqual(["classify"]);
  });

  it("rejects the canned v1 review wholesale — old wire shapes validate to nothing", async () => {
    // With no control override the fake answers with the v1 card review; a
    // desk bug that passed model output through unvalidated would hand the
    // device a carousel where section answers belong.
    await fetch(`${baseControl}/__control/complete`, {
      method: "POST",
      body: JSON.stringify({ content: null }),
    });
    const provisioned = await provisionStudy(deps, "jws");
    if (!provisioned.ok) return;

    const request = studyQuestionRequest.parse({
      schema: 1,
      family: "social_feed",
      questions: [
        { kind: "classify", reflections: [{ id: RID, text: "kettle's on" }] },
      ],
    });
    const res = await generateStudy(deps, provisioned.credit, request);
    expect(res).toEqual({ ok: true, answers: [] });
  });
});
