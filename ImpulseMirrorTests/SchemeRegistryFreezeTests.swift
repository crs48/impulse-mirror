import XCTest
@testable import ImpulseMirror

/// The catalog-key freeze (0091). `SchemeRegistry.Entry.key` is the value stored
/// inside users' Shortcuts automations (via `TargetAppEntity.id`) and on
/// `Target.catalogKey` — a persistent contract nothing in the build can protect.
/// This test is the tripwire: it hardcodes every key ever shipped, so *changing or
/// removing* one fails CI with an explanation instead of silently orphaning every
/// automation bound to it.
///
/// **Adding** an app is fine: add its key to `frozenKeys` in the same commit.
/// **Renaming** an app changes `name` only — the key is a historical token and
/// staying stale is correct ("x" keeps its key whatever X is called next).
final class SchemeRegistryFreezeTests: XCTestCase {

    /// Every key ever shipped, pinned to the scheme it was minted for, in registry
    /// order. The key half NEVER changes; the scheme half may change on a real
    /// scheme drift — edit the pair here in the same commit, consciously. Pinning
    /// the pair (not just the key set) is what catches a key *swap* between two
    /// entries, which would rebind users' automations to the wrong apps while
    /// leaving the set of keys intact.
    private static let frozenBindings: [(key: String, scheme: String)] = [
        ("instagram", "instagram://"),
        ("tiktok", "tiktok://"),
        ("x", "twitter://"),
        ("reddit", "reddit://"),
        ("facebook", "fb://"),
        ("threads", "barcelona://"),
        ("snapchat", "snapchat://"),
        ("pinterest", "pinterest://"),
        ("linkedin", "linkedin://"),
        ("tumblr", "tumblr://"),
        ("bereal", "bereal://"),
        ("nextdoor", "nextdoor://"),
        ("quora", "quora://"),
        ("rednote", "xhsdiscover://"),
        ("bluesky", "bluesky://"),
        ("mastodon", "mastodon://"),
        ("skool", "https://www.skool.com/"),
        ("youtube", "youtube://"),
        ("netflix", "nflx://"),
        ("twitch", "twitch://"),
        ("disney-plus", "disneyplus://"),
        ("hulu", "hulu://"),
        ("vimeo", "vimeo://"),
        ("apple-tv", "videos://"),
        ("prime-video", "aiv://"),
        ("crunchyroll", "crunchyroll://"),
        ("plex", "plex://"),
        ("peacock", "peacock://"),
        ("kick", "kick://"),
        ("tubi", "tubitv://"),
        ("max", "https://play.max.com/"),
        ("paramount-plus", "https://www.paramountplus.com/"),
        ("spotify", "spotify://"),
        ("apple-music", "music://"),
        ("soundcloud", "soundcloud://"),
        ("audible", "audible://"),
        ("overcast", "overcast://"),
        ("tidal", "tidal://"),
        ("pandora", "pandora://"),
        ("youtube-music", "youtubemusic://"),
        ("pocket-casts", "pktc://"),
        ("amazon-music", "https://music.amazon.com/"),
        ("whatsapp", "whatsapp://"),
        ("messenger", "fb-messenger://"),
        ("telegram", "tg://"),
        ("discord", "discord://"),
        ("slack", "slack://"),
        ("imessage", "sms://"),
        ("signal", "sgnl://"),
        ("viber", "viber://"),
        ("teams", "msteams://"),
        ("wechat", "weixin://"),
        ("groupme", "groupme://"),
        ("line", "https://line.me/R/nv/chat"),
        ("gmail", "googlegmail://"),
        ("outlook", "ms-outlook://"),
        ("spark", "readdle-spark://"),
        ("proton-mail", "protonmail://"),
        ("yahoo-mail", "ymail://"),
        ("apple-mail", "message://"),
        ("superhuman", "superhuman://"),
        ("hey", "hey://"),
        ("chatgpt", "chatgpt://"),
        ("claude", "claude://"),
        ("deepseek", "deepseek://"),
        ("grok", "https://grok.com"),
        ("gemini", "https://gemini.google.com/app/download/mobile"),
        ("perplexity", "https://www.perplexity.ai/search"),
        ("copilot", "https://copilot.microsoft.com/tasks"),
        ("meta-ai", "https://www.meta.ai/"),
        ("character-ai", "https://character.ai/profile/"),
        ("replika", "https://replika.com/chat"),
        ("substack", "substack://"),
        ("medium", "medium://"),
        ("apple-books", "ibooks://"),
        ("nyt", "nytimes://"),
        ("flipboard", "flipboard://"),
        ("feedly", "feedly://"),
        ("kindle", "kindle://"),
        ("wikipedia", "wikipedia://"),
        ("google-news", "googlenews://"),
        ("cnn", "cnn://"),
        ("bloomberg", "bloomberg://"),
        ("al-jazeera", "aljazeera://"),
        ("sky-news", "skynews://"),
        ("smartnews", "smartnews://"),
        ("news-break", "newsbreak://"),
        ("apple-news", "applenews://"),
        ("ap-news", "https://apnews.com/"),
        ("reuters", "https://www.reuters.com/"),
        ("washington-post", "https://www.washingtonpost.com/"),
        ("the-guardian", "https://www.theguardian.com/"),
        ("wsj", "https://www.wsj.com/market-data/quotes"),
        ("financial-times", "https://www.ft.com/video/"),
        ("ground-news", "https://ground.news/top"),
        ("newsmax", "https://www.newsmaxtv.com/"),
        ("libby", "https://libbyapp.com/"),
        ("fox-news", "https://www.foxnews.com/"),
        ("npr", "https://www.npr.org/sections/news"),
        ("cnbc", "https://www.cnbc.com/apps/news/"),
        ("clash-of-clans", "clashofclans://"),
        ("roblox", "roblox://"),
        ("candy-crush-saga", "candycrushsaga://"),
        ("royal-match", "royalmatch://"),
        ("monopoly-go", "monopolygo://"),
        ("coin-master", "coinmaster://"),
        ("homescapes", "homescapes://"),
        ("toon-blast", "toonblast://"),
        ("township", "township://"),
        ("hay-day", "hayday://"),
        ("clash-royale", "clashroyale://"),
        ("brawl-stars", "brawlstars://"),
        ("pokemon-go", "pokemongo://"),
        ("honkai-star-rail", "honkaistarrail://"),
        ("marvel-snap", "marvelsnap://"),
        ("bingo-blitz", "bingoblitz://"),
        ("subway-surfers", "subwaysurfers://"),
        ("free-fire", "freefire://"),
        ("among-us", "amongus://"),
        ("chess-com", "https://www.chess.com/home"),
        ("nyt-games", "https://www.nytimes.com/crosswords"),
        ("fortnite", "https://www.fortnite.com/play/"),
        ("amazon", "com.amazon.mobile.shopping://"),
        ("ebay", "ebay://"),
        ("walmart", "walmart://"),
        ("etsy", "etsy://"),
        ("target", "target://"),
        ("aliexpress", "aliexpress://"),
        ("poshmark", "poshmark://"),
        ("depop", "depop://"),
        ("stockx", "stockx://"),
        ("zara", "zara://"),
        ("costco", "costco://"),
        ("vinted", "https://www.vinted.co.uk/"),
        ("mercari", "https://www.mercari.com/"),
        ("handm", "https://www2.hm.com/"),
        ("sephora", "https://www.sephora.com/"),
        ("wayfair", "https://www.wayfair.com/"),
        ("best-buy", "https://www.bestbuy.com/"),
        ("asos", "https://www.asos.com/search/"),
        ("venmo", "venmo://"),
        ("paypal", "paypal://"),
        ("cash-app", "squarecash://"),
        ("coinbase", "com.coinbase.consumer://"),
        ("robinhood", "robinhood://"),
        ("revolut", "revolut://"),
        ("e-trade", "etrade://"),
        ("fidelity", "fidelity://"),
        ("webull", "https://act.webull.com/"),
        ("monzo", "https://monzo.com/app"),
        ("espn", "sportscenter://"),
        ("the-athletic", "theathletic://"),
        ("fotmob", "fotmob://"),
        ("thescore", "thescore://"),
        ("nba", "https://www.nba.com/standings"),
        ("nfl", "https://www.nfl.com/scores"),
        ("sleeper", "sleeper://"),
        ("polymarket", "polymarket://"),
        ("kalshi", "kalshi://"),
        ("draftkings", "https://sportsbook.draftkings.com/"),
        ("fanduel", "https://sportsbook.fanduel.com/"),
        ("bet365", "https://www.bet365.com/"),
        ("prizepicks", "https://app.prizepicks.com/"),
        ("tinder", "tinder://"),
        ("hinge", "hinge://"),
        ("bumble", "bumble://"),
        ("grindr", "grindr://"),
        ("okcupid", "okcupid://"),
        ("feeld", "feeld://"),
        ("raya", "raya://"),
        ("happn", "https://www.happn.com/hub"),
        ("duolingo", "duolingo://"),
        ("strava", "strava://"),
        ("myfitnesspal", "mfp://"),
        ("apple-fitness", "fitnessapp://"),
        ("finch", "finch://"),
        ("doordash", "doordash://"),
        ("uber-eats", "ubereats://"),
        ("deliveroo", "deliveroo://"),
        ("instacart", "instacart://"),
        ("just-eat", "justeat://"),
        ("postmates", "postmates://"),
        ("zomato", "zomato://"),
        ("swiggy", "swiggy://"),
        ("starbucks", "starbucks://"),
        ("grubhub", "https://www.grubhub.com/"),
        ("seamless", "https://www.seamless.com/"),
        ("wolt", "https://wolt.com/discovery"),
        ("zillow", "zillow://"),
        ("redfin", "redfin://"),
        ("rightmove", "rightmove://"),
        ("autotrader", "https://www.autotrader.com/"),
        ("chrome", "googlechrome://"),
        ("safari", "x-web-search://"),
    ]

    private static var frozenKeys: [String] { frozenBindings.map(\.key) }

    func testEveryShippedKeyIsStillPresentAndUnchanged() {
        let live = Set(SchemeRegistry.known.map(\.key))
        for key in Self.frozenKeys {
            XCTAssertTrue(live.contains(key),
                          "Frozen key '\(key)' is missing from SchemeRegistry. Keys are " +
                          "write-once: they live inside users' automations, and removing or " +
                          "renaming one silently breaks every binding. Restore it (renaming " +
                          "the app touches `name` only, never `key`).")
        }
    }

    func testKeysAreStillBoundToTheirApps() {
        for (key, scheme) in Self.frozenBindings {
            XCTAssertEqual(SchemeRegistry.entry(forKey: key)?.scheme, scheme,
                           "Key '\(key)' no longer pairs with scheme '\(scheme)'. If this " +
                           "is a real scheme drift, update the scheme half of this pair in " +
                           "the same commit. If you moved or reused the key on a different " +
                           "app, stop: that swaps which app users' automations intercept.")
        }
    }

    func testNewEntriesAreRegisteredInTheFreeze() {
        let frozen = Set(Self.frozenKeys)
        for entry in SchemeRegistry.known {
            XCTAssertTrue(frozen.contains(entry.key),
                          "Entry '\(entry.name)' has key '\(entry.key)' that is not in " +
                          "frozenKeys. New apps are welcome — append the key to frozenKeys " +
                          "in the same commit to place it under the freeze.")
        }
    }

    func testKeysAreUniqueAndSlugShaped() {
        let keys = SchemeRegistry.known.map(\.key)
        XCTAssertEqual(keys.count, Set(keys).count, "catalog keys must be unique")
        for key in keys {
            XCTAssertFalse(key.isEmpty)
            XCTAssertTrue(key.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" },
                          "'\(key)' — keys are lowercase slugs (letters, digits, hyphens)")
        }
    }

    func testKeyLookupsRoundTrip() {
        for entry in SchemeRegistry.known {
            XCTAssertEqual(SchemeRegistry.entry(forKey: entry.key)?.name, entry.name)
            XCTAssertEqual(SchemeRegistry.key(forScheme: entry.scheme), entry.key)
        }
        XCTAssertNil(SchemeRegistry.entry(forKey: "no-such-app"))
        XCTAssertNil(SchemeRegistry.key(forScheme: "customapp://"),
                     "a grandfathered custom scheme has no catalog key")
    }
}
