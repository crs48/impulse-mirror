-- 0079/0082 (WP4) — the study ledger: one row per PURCHASE of a week study.
--
-- The subscription's `entitlements` table keys on `original_transaction_id`
-- because a subscription is one thing renewed many times. A consumable is the
-- opposite — Apple mints a fresh `transaction_id` per purchase — so THAT is
-- the key here, and its PRIMARY KEY constraint is the replay defence: the
-- same JWS presented twice finds the same row and gets the same credit back.
-- The replay is deliberate. It is the lost-local-record recovery path: a
-- device that crashed before persisting its study, or was reinstalled,
-- re-presents its transaction and recovers the credit it already paid for.
--
-- `tier` records which product actually paid. The desk does not enforce the
-- client's first-vs-repeat selection rule — with no accounts and no device
-- ids it cannot (0082 finding 4, amended by 0083) — it records what was
-- charged so the ledger stays honest. CHECKed here as well as in code: the
-- same enforce-twice bet as `review_receipts`.
--
-- `credit` is the desk-minted opaque token the app presents to
-- /v1/study/generate. Unique so a credit resolves to exactly one purchase.
-- `generations` counts model calls against the credit, bounding what a
-- leaked one is worth (STUDY_GENERATION_CAP in study.ts).
--
-- Nothing personal lives here: a transaction id, a product id, two counters
-- and a random token. No reflection ever touches this table.

CREATE TABLE IF NOT EXISTS "study_ledger" (
	"transaction_id" text PRIMARY KEY NOT NULL,
	"product_id" text NOT NULL,
	"tier" text NOT NULL,
	"credit" text NOT NULL,
	"generations" integer DEFAULT 0 NOT NULL,
	"issued_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint

-- Two tiers, closed vocabulary (0082 finding 4).
ALTER TABLE "study_ledger" ADD CONSTRAINT "study_ledger_tier_closed"
	CHECK ("tier" IN ('first', 'repeat'));
--> statement-breakpoint

-- The generate route looks rows up by credit; uniqueness makes that lookup
-- an identity rather than a guess.
CREATE UNIQUE INDEX IF NOT EXISTS "study_ledger_credit"
	ON "study_ledger" ("credit");
