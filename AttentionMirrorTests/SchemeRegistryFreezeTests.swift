import XCTest
@testable import AttentionMirror

/// The catalog-key freeze (0068). `SchemeRegistry.Entry.key` is the value stored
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
        ("spotify", "spotify://"),
        ("apple-music", "music://"),
        ("soundcloud", "soundcloud://"),
        ("audible", "audible://"),
        ("overcast", "overcast://"),
        ("tidal", "tidal://"),
        ("pandora", "pandora://"),
        ("youtube-music", "youtubemusic://"),
        ("pocket-casts", "pktc://"),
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
        ("venmo", "venmo://"),
        ("paypal", "paypal://"),
        ("cash-app", "squarecash://"),
        ("coinbase", "com.coinbase.consumer://"),
        ("robinhood", "robinhood://"),
        ("revolut", "revolut://"),
        ("e-trade", "etrade://"),
        ("fidelity", "fidelity://"),
        ("espn", "sportscenter://"),
        ("the-athletic", "theathletic://"),
        ("fotmob", "fotmob://"),
        ("thescore", "thescore://"),
        ("sleeper", "sleeper://"),
        ("polymarket", "polymarket://"),
        ("kalshi", "kalshi://"),
        ("tinder", "tinder://"),
        ("hinge", "hinge://"),
        ("bumble", "bumble://"),
        ("grindr", "grindr://"),
        ("okcupid", "okcupid://"),
        ("feeld", "feeld://"),
        ("raya", "raya://"),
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
        ("zillow", "zillow://"),
        ("redfin", "redfin://"),
        ("rightmove", "rightmove://"),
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
