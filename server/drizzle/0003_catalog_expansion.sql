-- 0061 — the catalog grew from 33 apps to 190, and the corpus vocabulary with
-- it (one code per app, no buckets). `app_code` is a text column, so the codes
-- themselves need no migration; what changes is the withheld set the publish
-- path filters on.
--
-- Dating went from 3 apps to 11. Grindr and Scruff are the reason this
-- matters more than it used to: a reach for either infers sexual orientation
-- rather than sex life, which is a *more* direct Art. 9 inference than the
-- original three carried. Every one of them is withheld.
--
-- Adult apps are not in this list because they are not in the catalog: Apple
-- bans pornography from the App Store, so that reach is tracked as a website,
-- and web reaches never reach the corpus (ResearchPayload excludes them).

DROP VIEW IF EXISTS "publishable_app_by_hour";
--> statement-breakpoint

-- Same k-anonymity gate as 0001/0002 (>= 50 distinct contributions over >= 4
-- distinct weeks). Only the withheld set changed.
CREATE VIEW "publishable_app_by_hour" AS
SELECT
	c.app_code,
	c.hour,
	SUM(c.reaches)::bigint AS reaches,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
WHERE c.app_code NOT IN ('tinder','hinge','bumble','grindr','okcupid','match','feeld','raya','coffeemeetsbagel','happn','scruff')
GROUP BY c.app_code, c.hour
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint
GRANT SELECT ON "publishable_app_by_hour" TO am_corpus;
