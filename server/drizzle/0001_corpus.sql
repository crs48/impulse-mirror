-- The research corpus (0052).
--
-- Note what is ABSENT: no device id, no install uuid, no original_transaction_id,
-- no IP, no exact timestamp. There is no column by which a row could be joined to
-- `entitlements`, which is what makes Apple's "Data Not Linked to You" defensible
-- rather than aspirational.
CREATE TABLE "contributions" (
	"id" serial PRIMARY KEY NOT NULL,
	"week" text NOT NULL,
	"app_version" text NOT NULL,
	"platform" text NOT NULL,
	-- Date, not timestamp: the arrival *time* would partly reconstruct the
	-- foreground moment we went to the trouble of not sending.
	"received_on" date DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "cells" (
	"id" serial PRIMARY KEY NOT NULL,
	"contribution_id" integer NOT NULL,
	"app_code" text NOT NULL,
	"reason_code" text NOT NULL,
	"hour" integer NOT NULL,
	"reaches" integer NOT NULL,
	"opens" integer NOT NULL,
	"deliberation" text NOT NULL,
	CONSTRAINT "cells_hour_range" CHECK ("cells"."hour" between 0 and 23),
	CONSTRAINT "cells_reaches_positive" CHECK ("cells"."reaches" > 0),
	CONSTRAINT "cells_opens_sane" CHECK ("cells"."opens" >= 0 and "cells"."opens" <= "cells"."reaches")
);
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_contribution_id_contributions_id_fk"
	FOREIGN KEY ("contribution_id") REFERENCES "public"."contributions"("id")
	ON DELETE cascade ON UPDATE no action;
--> statement-breakpoint
-- Enforce the closed vocabularies in the DATABASE, not only in the client, so a
-- client bug or a forged request cannot widen them into free text. `/v1/contribute`
-- is unauthenticated by design (a credential would be an identifier), which makes
-- this the real boundary rather than a belt-and-braces nicety.
ALTER TABLE "cells" ADD CONSTRAINT "cells_reason_closed" CHECK ("cells"."reason_code" IN (
	'bored','seeking','habit','avoidance','lonely','anxious','tired','connect',
	'desire','notification','break','checking','other','none'));
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_app_closed" CHECK ("cells"."app_code" IN (
	'instagram','tiktok','x','reddit','facebook','threads','snapchat','pinterest',
	'linkedin','tumblr','bereal','youtube','netflix','twitch','disney','hulu',
	'spotify','whatsapp','messenger','telegram','discord','slack','imessage',
	'applenews','substack','medium','amazon','ebay','temu','shein','tinder',
	'hinge','bumble','other'));
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_deliberation_closed"
	CHECK ("cells"."deliberation" IN ('quick','considered','long'));
--> statement-breakpoint
ALTER TABLE "contributions" ADD CONSTRAINT "contributions_platform_closed"
	CHECK ("contributions"."platform" IN ('iOS','macOS'));
--> statement-breakpoint
ALTER TABLE "contributions" ADD CONSTRAINT "contributions_week_shape"
	CHECK ("contributions"."week" ~ '^[0-9]{4}-W[0-9]{2}$');
--> statement-breakpoint
CREATE INDEX "cells_contribution_idx" ON "cells" ("contribution_id");
--> statement-breakpoint
CREATE INDEX "contributions_week_idx" ON "contributions" ("week");
--> statement-breakpoint

-- ===========================================================================
-- The publish gate. Nothing reaches a chart except through these views.
--
-- k = 50, matching Google's Privacy Sandbox threshold. The cost is real and is
-- stated in the methodology note: relative to k=3, ~65% of cohorts survive k=5
-- and ~38% survive k=10, so at k=50 only broad claims are publishable. That is
-- the point, not a limitation to work around.
--
-- The contributor count is DISTINCT (week, contribution) pairs, which resolves
-- 0052's open question: one device contributing 50 weeks must NOT satisfy k=50.
-- Because we hold no device identifier, "50 distinct devices" is not expressible;
-- what IS expressible and meaningfully stronger than a raw row count is "50
-- distinct contributions spread over at least 4 distinct weeks". A single device
-- would need to run for a year to fake that, and the k-anonymity claim we publish
-- is worded to match exactly what this computes.
-- ===========================================================================
CREATE VIEW "publishable_reason_by_hour" AS
SELECT
	c.reason_code,
	c.hour,
	SUM(c.reaches)::bigint AS reaches,
	SUM(c.opens)::bigint AS opens,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
WHERE c.app_code NOT IN ('tinder','hinge','bumble')
GROUP BY c.reason_code, c.hour
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint
CREATE VIEW "publishable_app_by_reason" AS
SELECT
	c.app_code,
	c.reason_code,
	SUM(c.reaches)::bigint AS reaches,
	SUM(c.opens)::bigint AS opens,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
WHERE c.app_code NOT IN ('tinder','hinge','bumble')
GROUP BY c.app_code, c.reason_code
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint
CREATE VIEW "publishable_deliberation" AS
SELECT
	c.deliberation,
	c.reason_code,
	SUM(c.reaches)::bigint AS reaches,
	SUM(c.opens)::bigint AS opens,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
WHERE c.app_code NOT IN ('tinder','hinge','bumble')
GROUP BY c.deliberation, c.reason_code
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint

-- ===========================================================================
-- The corpus role. `am_corpus` may write the corpus and read the publish views,
-- and has NO privilege on `entitlements` or `audit_events` — so even a SQL
-- injection in the ingest route cannot reach the subscription pseudonym.
--
-- Idempotent, and password-free: Railway/managed Postgres wants the password set
-- out of band (ALTER ROLE am_corpus PASSWORD '...') rather than committed here.
-- ===========================================================================
DO $$
BEGIN
	IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'am_corpus') THEN
		CREATE ROLE am_corpus LOGIN;
	END IF;
END
$$;
--> statement-breakpoint
GRANT USAGE ON SCHEMA public TO am_corpus;
--> statement-breakpoint
GRANT INSERT, SELECT ON "contributions", "cells" TO am_corpus;
--> statement-breakpoint
GRANT USAGE, SELECT ON SEQUENCE "contributions_id_seq", "cells_id_seq" TO am_corpus;
--> statement-breakpoint
GRANT SELECT ON "publishable_reason_by_hour", "publishable_app_by_reason",
	"publishable_deliberation" TO am_corpus;
--> statement-breakpoint
-- The point of the whole exercise: no path from the corpus role to the pseudonym.
REVOKE ALL ON "entitlements" FROM am_corpus;
--> statement-breakpoint
REVOKE ALL ON "audit_events" FROM am_corpus;
