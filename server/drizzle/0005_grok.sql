-- Grok joins the catalog (2026-08-06), the first universal-link entry: the
-- app ships no URL scheme, so the client opens https://grok.com with
-- .universalLinksOnly. The corpus does not care how the app opens -- a cell
-- is app x hour x reaches either way -- but the closed vocabulary does.
--
-- Same rebuild as 0004, one code longer. NULL still passes (bucketed cells).
ALTER TABLE "cells" DROP CONSTRAINT IF EXISTS "cells_app_closed";
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_app_closed" CHECK ("cells"."app_code" IN (
	'instagram','tiktok','x','reddit','facebook','threads','snapchat',
	'pinterest','linkedin','tumblr','bereal','nextdoor','quora','rednote',
	'bluesky','mastodon','youtube','netflix','twitch','disney','hulu','vimeo',
	'appletv','primevideo','crunchyroll','plex','peacock','kick','tubi',
	'spotify','applemusic','soundcloud','audible','overcast','tidal','pandora',
	'youtubemusic','pocketcasts','whatsapp','messenger','telegram','discord',
	'slack','imessage','signal','viber','teams','wechat','groupme','gmail',
	'outlook','spark','protonmail','yahoomail','applemail','superhuman','hey',
	'chatgpt','claude','deepseek','grok','substack','medium','applebooks','nyt',
	'flipboard','feedly','kindle','wikipedia','googlenews','cnn','bloomberg',
	'aljazeera','skynews','smartnews','newsbreak','clashofclans','roblox',
	'candycrushsaga','royalmatch','monopolygo','coinmaster','homescapes',
	'toonblast','township','hayday','clashroyale','brawlstars','pokémongo',
	'honkaistarrail','marvelsnap','bingoblitz','subwaysurfers','freefire',
	'amongus','amazon','ebay','walmart','etsy','target','aliexpress',
	'poshmark','depop','stockx','zara','costco','venmo','paypal','cashapp',
	'coinbase','robinhood','revolut','etrade','fidelity','espn','theathletic',
	'fotmob','thescore','sleeper','polymarket','kalshi','tinder','hinge',
	'bumble','grindr','okcupid','feeld','raya','duolingo','strava',
	'myfitnesspal','applefitness','finch','doordash','ubereats','deliveroo',
	'instacart','justeat','postmates','zomato','swiggy','starbucks','zillow',
	'redfin','rightmove','other'));
