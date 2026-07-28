-- 0054: the corpus carries only what the app measures — app x hour x reaches.
--
-- The 0045 merge left two placeholder dimensions (`reason_code`, always 'none';
-- `deliberation`, always 'quick') and an `opens` count the product no longer
-- tracks. Worse, `publishable_deliberation` had no SQL exclusion for the
-- placeholder: once past k=50 it would happily have published a 100%-'quick'
-- "finding". The exclusion rule lived in prose only. Agreed at the 0052 sync-up:
-- remove the dimensions rather than widen them.
--
-- Existing rows lose the placeholder columns (nothing of value is lost: reason
-- was always 'none', deliberation always 'quick'; opens is a metric we no longer
-- report on).
DROP VIEW "publishable_reason_by_hour";
--> statement-breakpoint
DROP VIEW "publishable_app_by_reason";
--> statement-breakpoint
DROP VIEW "publishable_deliberation";
--> statement-breakpoint
ALTER TABLE "cells" DROP CONSTRAINT "cells_reason_closed";
--> statement-breakpoint
ALTER TABLE "cells" DROP CONSTRAINT "cells_deliberation_closed";
--> statement-breakpoint
ALTER TABLE "cells" DROP CONSTRAINT "cells_opens_sane";
--> statement-breakpoint
ALTER TABLE "cells" DROP COLUMN "reason_code";
--> statement-breakpoint
ALTER TABLE "cells" DROP COLUMN "deliberation";
--> statement-breakpoint
ALTER TABLE "cells" DROP COLUMN "opens";
--> statement-breakpoint

-- The one honest view: app x hour x reaches. Same k-anonymity gate as before
-- (>= 50 distinct contributions over >= 4 distinct weeks — see 0001's rationale),
-- dating apps still withheld.
CREATE VIEW "publishable_app_by_hour" AS
SELECT
	c.app_code,
	c.hour,
	SUM(c.reaches)::bigint AS reaches,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
WHERE c.app_code NOT IN ('tinder','hinge','bumble')
GROUP BY c.app_code, c.hour
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint
GRANT SELECT ON "publishable_app_by_hour" TO am_corpus;
