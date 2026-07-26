-- 0045 merge: the app's Reach/Open model records no decision timing, so clients
-- now report deliberation as 'unknown' — honest absence rather than a fabricated
-- bucket. Widen the closed vocabulary to admit it; everything else stands.
-- (Whether the deliberation dimension returns for real is a 0052 sync-up
-- decision; see the "Model note" in the 0052 exploration.)
ALTER TABLE "cells" DROP CONSTRAINT "cells_deliberation_closed";
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_deliberation_closed"
	CHECK ("cells"."deliberation" IN ('quick','considered','long','unknown'));
