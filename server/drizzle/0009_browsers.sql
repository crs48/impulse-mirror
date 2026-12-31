-- Chrome and Safari join the catalog (0094).
--
-- Same rebuild as 0008, two codes longer. NULL still passes (bucketed cells).
ALTER TABLE "cells" DROP CONSTRAINT IF EXISTS "cells_app_closed";
--> statement-breakpoint
ALTER TABLE "cells" ADD CONSTRAINT "cells_app_closed" CHECK ("cells"."app_code" IN (
	'instagram','tiktok','x','reddit','facebook','threads','snapchat',
	'pinterest','linkedin','tumblr','bereal','nextdoor','quora','rednote',
	'bluesky','mastodon','skool','youtube','netflix','twitch','disney','hulu',
	'vimeo','appletv','primevideo','crunchyroll','plex','peacock','kick','tubi',
	'max','paramount','spotify','applemusic','soundcloud','audible','overcast',
	'tidal','pandora','youtubemusic','pocketcasts','amazonmusic','whatsapp',
	'messenger','telegram','discord','slack','imessage','signal','viber','teams',
	'wechat','groupme','line','gmail','outlook','spark','protonmail','yahoomail',
	'applemail','superhuman','hey','chatgpt','claude','deepseek','grok','gemini',
	'perplexity','copilot','metaai','characterai','replika','substack','medium',
	'applebooks','nyt','flipboard','feedly','kindle','wikipedia','googlenews',
	'cnn','bloomberg','aljazeera','skynews','smartnews','newsbreak','applenews',
	'apnews','reuters','washingtonpost','theguardian','wsj','financialtimes',
	'groundnews','newsmax','libby','foxnews','npr','cnbc','clashofclans',
	'roblox','candycrushsaga','royalmatch','monopolygo','coinmaster',
	'homescapes','toonblast','township','hayday','clashroyale','brawlstars',
	'pokémongo','honkaistarrail','marvelsnap','bingoblitz','subwaysurfers',
	'freefire','amongus','chesscom','nytgames','fortnite','amazon','ebay',
	'walmart','etsy','target','aliexpress','poshmark','depop','stockx','zara',
	'costco','vinted','mercari','hm','sephora','wayfair','bestbuy','asos',
	'venmo','paypal','cashapp','coinbase','robinhood','revolut','etrade',
	'fidelity','webull','monzo','espn','theathletic','fotmob','thescore','nba',
	'nfl','sleeper','polymarket','kalshi','draftkings','fanduel','bet365',
	'prizepicks','tinder','hinge','bumble','grindr','okcupid','feeld','raya',
	'happn','duolingo','strava','myfitnesspal','applefitness','finch','doordash',
	'ubereats','deliveroo','instacart','justeat','postmates','zomato','swiggy',
	'starbucks','grubhub','seamless','wolt','zillow','redfin','rightmove',
	'autotrader','chrome','safari','other'));
