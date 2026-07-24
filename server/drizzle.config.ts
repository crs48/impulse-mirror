import { defineConfig } from "drizzle-kit";

// Migrations are generated into ./drizzle and applied at release (see
// railway.json startCommand: `pnpm migrate && pnpm start`).
export default defineConfig({
  schema: "./src/db.ts",
  out: "./drizzle",
  dialect: "postgresql",
  dbCredentials: {
    url: process.env.DATABASE_URL ?? "postgres://localhost:5432/attention_mirror",
  },
});
