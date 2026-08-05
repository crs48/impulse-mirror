-- 0061 second pass — cells gain a category, and the withheld list retires.
--
-- The client now buckets the sensitive categories before sending: a dating or
-- news app arrives as its category with `app_code` NULL, so the specific app
-- never reaches this database. That is a stronger guarantee than the previous
-- arrangement, which stored the app and filtered it at publish time from a
-- hand-maintained list -- a list that had to be edited every time the catalog
-- grew and had already gone stale once.
--
-- The publish-time filter goes with it. A view gated at >= 50 distinct
-- contributions over >= 4 weeks, over rows carrying no identifier, is aggregate
-- statistics rather than personal data, so there is no Art. 9 attachment to a
-- published "dating apps peak at 11pm" and no reason to withhold it.

ALTER TABLE "cells" ADD COLUMN "category_code" text;
--> statement-breakpoint

-- Existing rows predate the dimension. Their category is unknown rather than
-- absent, and `other` is the honest value for that.
UPDATE "cells" SET "category_code" = 'other' WHERE "category_code" IS NULL;
--> statement-breakpoint
ALTER TABLE "cells" ALTER COLUMN "category_code" SET NOT NULL;
--> statement-breakpoint

-- Nullable now: a bucketed cell has a category and no app.
ALTER TABLE "cells" ALTER COLUMN "app_code" DROP NOT NULL;
--> statement-breakpoint

DROP VIEW IF EXISTS "publishable_app_by_hour";
--> statement-breakpoint

-- Per-app, for the categories that send an app at all. Unchanged gate.
CREATE VIEW "publishable_app_by_hour" AS
SELECT
	c.app_code,
	c.hour,
	SUM(c.reaches)::bigint AS reaches,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
WHERE c.app_code IS NOT NULL
GROUP BY c.app_code, c.hour
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint
GRANT SELECT ON "publishable_app_by_hour" TO am_corpus;
--> statement-breakpoint

-- Per-category, which is the only view the bucketed categories appear in, and
-- the one where the long tail finally clears the floor: forty thin retail apps
-- that never made it individually are one fat "shopping" row here.
CREATE VIEW "publishable_category_by_hour" AS
SELECT
	c.category_code,
	c.hour,
	SUM(c.reaches)::bigint AS reaches,
	COUNT(DISTINCT c.contribution_id)::int AS contributions,
	COUNT(DISTINCT b.week)::int AS weeks
FROM cells c
JOIN contributions b ON b.id = c.contribution_id
GROUP BY c.category_code, c.hour
HAVING COUNT(DISTINCT c.contribution_id) >= 50
	AND COUNT(DISTINCT b.week) >= 4;
--> statement-breakpoint
GRANT SELECT ON "publishable_category_by_hour" TO am_corpus;
--> statement-breakpoint

-- The closed-vocabulary CHECK on app_code still listed the ORIGINAL 33 codes.
-- Neither 0003 nor the rest of this migration touched it, so every code the
-- catalog gained in 0061 -- chatgpt, duolingo, every game, every news outlet --
-- would have been rejected on insert, and the expansion would have failed at
-- ingest rather than anywhere visible. Rebuilt from the current vocabulary.
--
-- NULL passes a CHECK (the IN yields NULL, and a CHECK only fails on FALSE),
-- which is what lets a bucketed cell carry no app at all.
ALTER TABLE "cells" DROP CONSTRAINT IF EXISTS "cells_app_closed";
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_app_closed" CHECK ("cells"."app_code" IN (
	'instagram','tiktok','x','reddit','facebook','threads','snapchat',
	'pinterest','linkedin','tumblr','bereal','nextdoor','quora','rednote',
	'bluesky','mastodon','youtube','netflix','twitch','disney','hulu','vimeo',
	'appletv','primevideo','max','crunchyroll','plex','peacock','paramount',
	'kick','tubi','spotify','applemusic','soundcloud','audible','overcast',
	'tidal','pandora','youtubemusic','pocketcasts','amazonmusic','whatsapp',
	'messenger','telegram','discord','slack','imessage','signal','viber',
	'teams','wechat','line','kakaotalk','groupme','gmail','outlook','spark',
	'protonmail','yahoomail','fastmail','applemail','superhuman','hey',
	'chatgpt','claude','gemini','grok','perplexity','copilot','deepseek',
	'metaai','characterai','replika','applenews','substack','medium','pocket',
	'applebooks','nyt','bbcnews','flipboard','feedly','kindle','wikipedia',
	'washingtonpost','theguardian','libby','googlenews','cnn','reuters',
	'apnews','bloomberg','wsj','financialtimes','npr','aljazeera','skynews',
	'groundnews','smartnews','newsbreak','foxnews','newsmax','msnbc',
	'politico','thehill','clashofclans','wordswithfriends','roblox',
	'minecraft','candycrushsaga','royalmatch','monopolygo','coinmaster',
	'gardenscapes','homescapes','toonblast','township','hayday','clashroyale',
	'brawlstars','pokémongo','genshinimpact','honkaistarrail','marvelsnap',
	'dicedreams','solitairegrandharvest','bingoblitz','8ballpool','chesscom',
	'nytgames','subwaysurfers','fortnite','callofdutymobile','pubgmobile',
	'freefire','amongus','amazon','ebay','temu','shein','walmart','etsy',
	'target','aliexpress','poshmark','depop','vinted','mercari','stockx',
	'asos','zara','hm','bestbuy','costco','wayfair','sephora','venmo','paypal',
	'cashapp','coinbase','robinhood','revolut','binance','cryptocom','webull',
	'etrade','fidelity','monzo','espn','nba','nfl','theathletic',
	'bleacherreport','sofascore','fotmob','thescore','draftkings','fanduel',
	'bet365','stake','betmgm','caesars','espnbet','fanatics','prizepicks',
	'underdog','sleeper','polymarket','kalshi','tinder','hinge','bumble',
	'grindr','okcupid','match','feeld','raya','coffeemeetsbagel','happn',
	'scruff','duolingo','strava','myfitnesspal','applefitness','finch',
	'doordash','ubereats','deliveroo','instacart','justeat','grubhub',
	'postmates','seamless','wolt','zomato','swiggy','starbucks','zillow',
	'redfin','rightmove','autotrader','other'));
--> statement-breakpoint

-- The category is a closed vocabulary too, and the database should say so
-- rather than trusting the client's zod schema to be the only gate.
ALTER TABLE "cells" ADD CONSTRAINT "cells_category_closed" CHECK ("cells"."category_code" IN (
	'social','video','music','messaging','mail','ai','news','games','shopping',
	'finance','sports','gambling','dating','habit','delivery','browsing',
	'other'));
