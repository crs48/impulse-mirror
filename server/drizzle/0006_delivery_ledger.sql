-- 0063 — the delivery ledger: a finish ping for every paid week.
--
-- `entitlements.issued_at` is a START ping (an install renewed a key, so it woke
-- up and tried). This table is the FINISH ping, and the pair is what turns
-- "somebody paid us and got nothing, and we never found out" into a query:
--
--   receipt present            -> settled, with its outcome
--   no receipt, renewed lately -> started and vanished  (OUR bug)
--   neither                    -> the device never woke (dormant / uninstalled)
--
-- Coarse on purpose, and the coarseness is the privacy design rather than
-- laziness: `received_on` is a DATE like `contributions.received_on`, because an
-- arrival *time* would partly reconstruct the foreground moment. There is no
-- wake source, no latency, no model id and no free-text column — every field is
-- a closed vocabulary or a week key, so the table is structurally incapable of
-- carrying what the review said.
--
-- The vocabularies are CHECKed here as well as in zod. Same bet as the corpus:
-- a privacy property worth having is a privacy property worth enforcing twice.

CREATE TABLE IF NOT EXISTS "review_receipts" (
	"original_transaction_id" text NOT NULL,
	"week" text NOT NULL,
	"outcome" text NOT NULL,
	"error_code" text,
	"received_on" date DEFAULT now() NOT NULL,
	CONSTRAINT "review_receipts_pk" PRIMARY KEY("original_transaction_id","week")
);
--> statement-breakpoint

-- The device's own close key, verbatim: `2026-08-09`, or `2026-08-09-08` under a
-- multi-close cadence (the hour is what stops two closes on one day colliding).
-- Never recomputed server-side — the close is local to the device's timezone.
ALTER TABLE "review_receipts" ADD CONSTRAINT "review_receipts_week_shape"
	CHECK ("week" ~ '^\d{4}-\d{2}-\d{2}(-\d{2})?$');
--> statement-breakpoint

-- Terminal states only. `retry` is deliberately absent: an unsettled week is not
-- a delivery outcome, it is the pipeline still working, and reporting it would
-- make "did this week land" unanswerable from this table.
ALTER TABLE "review_receipts" ADD CONSTRAINT "review_receipts_outcome_closed"
	CHECK ("outcome" IN ('produced', 'silent', 'failed'));
--> statement-breakpoint

-- `ReviewError.telemetryCode` plus the two coordinator-local codes
-- (`fetch_threw`, `save_threw`). `upstream_<status>` is a family rather than a
-- literal, so it is matched by shape — three digits at most, which is what keeps
-- this a pattern and not a wildcard.
ALTER TABLE "review_receipts" ADD CONSTRAINT "review_receipts_error_closed"
	CHECK ("error_code" IS NULL OR "error_code" ~
		'^(below_floor|missing_key|malformed_response|truncated|fetch_threw|save_threw|upstream_[0-9]{1,3})$');
--> statement-breakpoint

-- The sweep reads by id and by arrival date; the primary key covers the first.
CREATE INDEX IF NOT EXISTS "review_receipts_received_on"
	ON "review_receipts" ("received_on");
