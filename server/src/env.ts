import { z } from "zod";

/// Fail fast at boot if the environment is misconfigured, rather than at the
/// first request (0044). Every field the desk needs, validated once.
const schema = z.object({
  DATABASE_URL: z.string().url(),
  OPENROUTER_MANAGEMENT_KEY: z.string().min(1),
  APPLE_ENVIRONMENT: z.enum(["Sandbox", "Production"]),
  BUNDLE_ID: z.string().min(1),
  PRODUCT_ID: z.string().min(1),
  REVIEW_MODEL: z.string().min(1),
  PROMPT_VERSION: z.string().min(1).default("v5"),
  WEEKLY_LIMIT_USD: z.coerce.number().positive().default(0.05),
  INTERNAL_TOKEN: z.string().min(1),
  ALERT_WEBHOOK: z.string().url().optional(),
  ISSUANCE_ALERT_THRESHOLD: z.coerce.number().int().positive().default(200),
  PORT: z.coerce.number().int().positive().default(3000),
  // 0052 — Sentry, optional. Absent means the desk reports nothing, which is the
  // right default for a fork and for CI. Validated here so a typo fails at boot
  // rather than silently disabling error reporting; the value is *consumed* in
  // src/instrument.ts, which must run before this module (see the --import flag).
  SENTRY_DSN: z.string().url().optional(),
});

export type Env = z.infer<typeof schema>;

export function loadEnv(source: NodeJS.ProcessEnv = process.env): Env {
  const parsed = schema.safeParse(source);
  if (!parsed.success) {
    const issues = parsed.error.issues
      .map((i) => `  ${i.path.join(".")}: ${i.message}`)
      .join("\n");
    throw new Error(`Invalid environment:\n${issues}`);
  }
  return parsed.data;
}
