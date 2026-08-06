-- 0065 — app requests: which apps people want that the catalog does not have.
--
-- This is the ONLY table in the system that holds words a user typed. Every
-- constraint below exists to keep that narrow rather than to validate input:
--
--   * `name` is capped at 64 characters and restricted to the characters real
--     app names contain. The client enforces the same rule; this is the second
--     enforcement, because the route is unauthenticated by design and a column
--     that accepts anything is a place to store anything.
--   * `received_on` is a DATE, not a timestamp, like `contributions` and
--     `review_receipts` before it: an arrival *time* would partly reconstruct
--     the moment somebody was staring at a screen they wanted to leave.
--   * There is no device id, no install uuid, no `original_transaction_id`, no
--     IP and no email — nothing that joins to `entitlements`, and nothing that
--     answers "who asked for this". The question the table can answer is "how
--     many asked", which is the only one we need: the count per name decides
--     which of the wishlist's ~76 scheme hunts is worth an afternoon.
--
-- `status` is for whoever works the queue. It is never sent back to the app:
-- the app answers a requester from its own shipped wishlist, which is a fact
-- about the APP rather than about the REQUEST, so no lookup is involved and
-- nothing leaks about which names we have declined.

CREATE TABLE IF NOT EXISTS "app_requests" (
	"id" serial PRIMARY KEY NOT NULL,
	"name" text NOT NULL,
	"platform" text NOT NULL,
	"app_version" text NOT NULL,
	"received_on" date DEFAULT now() NOT NULL,
	"status" text DEFAULT 'new' NOT NULL,
	CONSTRAINT "app_requests_name_length" CHECK (char_length("app_requests"."name") between 1 and 64),
	CONSTRAINT "app_requests_name_charset" CHECK ("app_requests"."name" ~ '^[[:alnum:] +.&''’!:-]+$'),
	CONSTRAINT "app_requests_platform" CHECK ("app_requests"."platform" in ('iOS', 'macOS')),
	CONSTRAINT "app_requests_status" CHECK ("app_requests"."status" in ('new', 'queued', 'shipped', 'declined'))
);
--> statement-breakpoint
-- Grouping by name is the whole read pattern: "which app has been asked for
-- most" is the question this table exists to answer.
CREATE INDEX IF NOT EXISTS "app_requests_name_idx" ON "app_requests" ("name");
