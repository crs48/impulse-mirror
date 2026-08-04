import Foundation

/// Built-in URL schemes for common target apps, used to deep-link the user
/// back after they choose to proceed (0001).
///
/// Since 0059 this list is also the **ceiling**: the custom-app form is gone, so an
/// app that is not here cannot be tracked at all (targets a pre-0059 build created
/// are grandfathered, but no new ones can be made). Adding an app is a code change,
/// and a scheme that drifts is our bug rather than the user's workaround.
///
/// 0061 grew it from 33 apps to ~190 across 16 categories. Two rules came with
/// that size:
///
/// 1. **Every scheme is confirmed on a device before it ships.** Schemes are
///    undocumented by nature and drift between app versions, so a catalog this
///    size cannot be assembled from community lists and trusted. Those lists are
///    where candidates come from; the device is what makes them entries.
/// 2. **`target.open_failed` is how we hear about drift afterwards.** A scheme
///    that stops working is recorded in the failure ledger and shows up as a rate
///    in the weekly runbook. Nothing here promises a scheme still works — only
///    that it did when it was added.
///
/// Symbols are per-category defaults for everything added in 0061. That is
/// deliberate: SF Symbols do not scale to 190 apps, real iconography is a design
/// decision that has not been made yet, and in a search-first list the *name*
/// does the identifying.
enum SchemeRegistry {
    /// Grouping for the add-app picker (0031, expanded 0061) — metadata only;
    /// every app gets the same runtime-generated per-app action regardless of
    /// category. The order here is the order the picker reads in.
    enum Category: String, CaseIterable {
        case social, video, music, messaging, mail, ai, news, games, shopping, finance, sports, gambling, dating, habit, delivery, browsing
        var title: String {
            switch self {
            case .social:     return "Social & feed"
            case .video:      return "Video & streaming"
            case .music:      return "Music & audio"
            case .messaging:  return "Messaging"
            case .mail:       return "Mail"
            case .ai:         return "AI & chat"
            case .news:       return "News & reading"
            case .games:      return "Games"
            case .shopping:   return "Shopping"
            case .finance:    return "Finance & trading"
            case .sports:     return "Sports"
            case .gambling:   return "Gambling & prediction"
            case .dating:     return "Dating"
            case .habit:      return "Habit & streak"
            case .delivery:   return "Food delivery"
            case .browsing:   return "Browsing & lurking"
            }
        }
    }

    struct Entry: Identifiable, Hashable {
        var id: String { scheme.isEmpty ? name : scheme }
        let name: String
        /// The custom scheme. Optional by type so an app whose scheme resists
        /// discovery can still ship: it tracks, charts, and appears in the
        /// weekly review, and only the "Open" shortcut is missing.
        let scheme: String
        let symbol: String
        let category: Category
    }

    /// Well-known custom URL schemes for common apps (0001, expanded 0061).
    /// These aren't published by Apple and can drift between app versions —
    /// `openURL` reports the failure, which becomes a `target.open_failed`
    /// ledger row rather than a silently dead button.
    /// An app not listed here cannot be tracked at all since 0059.
    static let known: [Entry] = [
        // Social & feed
        Entry(name: "Instagram", scheme: "instagram://", symbol: "camera", category: .social),
        Entry(name: "TikTok", scheme: "tiktok://", symbol: "music.note", category: .social),
        Entry(name: "X", scheme: "twitter://", symbol: "bird", category: .social),
        Entry(name: "Reddit", scheme: "reddit://", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Facebook", scheme: "fb://", symbol: "person.2", category: .social),
        Entry(name: "Threads", scheme: "barcelona://", symbol: "at", category: .social),
        Entry(name: "Snapchat", scheme: "snapchat://", symbol: "camera.fill", category: .social),
        Entry(name: "Pinterest", scheme: "pinterest://", symbol: "pin.fill", category: .social),
        Entry(name: "LinkedIn", scheme: "linkedin://", symbol: "briefcase.fill", category: .social),
        Entry(name: "Tumblr", scheme: "tumblr://", symbol: "text.bubble.fill", category: .social),
        Entry(name: "BeReal", scheme: "bereal://", symbol: "circle.circle", category: .social),
        Entry(name: "Nextdoor", scheme: "nextdoor://", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Quora", scheme: "quora://", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "RedNote", scheme: "xhsdiscover://", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Bluesky", scheme: "bluesky://", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Mastodon", scheme: "mastodon://", symbol: "bubble.left.and.bubble.right", category: .social),
        // Video & streaming
        Entry(name: "YouTube", scheme: "youtube://", symbol: "play.rectangle", category: .video),
        Entry(name: "Netflix", scheme: "nflx://", symbol: "film.fill", category: .video),
        Entry(name: "Twitch", scheme: "twitch://", symbol: "gamecontroller.fill", category: .video),
        Entry(name: "Disney+", scheme: "disneyplus://", symbol: "sparkles.tv", category: .video),
        Entry(name: "Hulu", scheme: "hulu://", symbol: "tv", category: .video),
        Entry(name: "Vimeo", scheme: "vimeo://", symbol: "play.rectangle", category: .video),
        Entry(name: "Apple TV", scheme: "videos://", symbol: "play.rectangle", category: .video),
        Entry(name: "Prime Video", scheme: "aiv://", symbol: "play.rectangle", category: .video),
        Entry(name: "Max", scheme: "hbomax://", symbol: "play.rectangle", category: .video),
        Entry(name: "Crunchyroll", scheme: "crunchyroll://", symbol: "play.rectangle", category: .video),
        Entry(name: "Plex", scheme: "plex://", symbol: "play.rectangle", category: .video),
        Entry(name: "Peacock", scheme: "peacock://", symbol: "play.rectangle", category: .video),
        Entry(name: "Paramount+", scheme: "paramountplus://", symbol: "play.rectangle", category: .video),
        Entry(name: "Kick", scheme: "kick://", symbol: "play.rectangle", category: .video),
        Entry(name: "Tubi", scheme: "tubitv://", symbol: "play.rectangle", category: .video),
        // Music & audio
        Entry(name: "Spotify", scheme: "spotify://", symbol: "headphones", category: .music),
        Entry(name: "Apple Music", scheme: "music://", symbol: "headphones", category: .music),
        Entry(name: "Apple Books", scheme: "ibooks://", symbol: "headphones", category: .music),
        Entry(name: "SoundCloud", scheme: "soundcloud://", symbol: "headphones", category: .music),
        Entry(name: "Audible", scheme: "audible://", symbol: "headphones", category: .music),
        Entry(name: "Overcast", scheme: "overcast://", symbol: "headphones", category: .music),
        Entry(name: "Tidal", scheme: "tidal://", symbol: "headphones", category: .music),
        Entry(name: "Pandora", scheme: "pandora://", symbol: "headphones", category: .music),
        Entry(name: "YouTube Music", scheme: "youtubemusic://", symbol: "headphones", category: .music),
        Entry(name: "Pocket Casts", scheme: "pktc://", symbol: "headphones", category: .music),
        Entry(name: "Amazon Music", scheme: "amazonmusic://", symbol: "headphones", category: .music),
        // Messaging
        Entry(name: "WhatsApp", scheme: "whatsapp://", symbol: "phone.bubble", category: .messaging),
        Entry(name: "Messenger", scheme: "fb-messenger://", symbol: "ellipsis.message.fill", category: .messaging),
        Entry(name: "Telegram", scheme: "tg://", symbol: "paperplane.fill", category: .messaging),
        Entry(name: "Discord", scheme: "discord://", symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(name: "Slack", scheme: "slack://", symbol: "number", category: .messaging),
        Entry(name: "iMessage", scheme: "sms://", symbol: "message.fill", category: .messaging),
        Entry(name: "Signal", scheme: "sgnl://", symbol: "message", category: .messaging),
        Entry(name: "Viber", scheme: "viber://", symbol: "message", category: .messaging),
        Entry(name: "Teams", scheme: "msteams://", symbol: "message", category: .messaging),
        Entry(name: "WeChat", scheme: "weixin://", symbol: "message", category: .messaging),
        Entry(name: "LINE", scheme: "line://", symbol: "message", category: .messaging),
        Entry(name: "KakaoTalk", scheme: "kakaotalk://", symbol: "message", category: .messaging),
        Entry(name: "GroupMe", scheme: "groupme://", symbol: "message", category: .messaging),
        // Mail
        Entry(name: "Gmail", scheme: "googlegmail://", symbol: "envelope", category: .mail),
        Entry(name: "Outlook", scheme: "ms-outlook://", symbol: "envelope", category: .mail),
        Entry(name: "Spark", scheme: "readdle-spark://", symbol: "envelope", category: .mail),
        Entry(name: "Proton Mail", scheme: "protonmail://", symbol: "envelope", category: .mail),
        Entry(name: "Yahoo Mail", scheme: "ymail://", symbol: "envelope", category: .mail),
        Entry(name: "Fastmail", scheme: "fastmail://", symbol: "envelope", category: .mail),
        Entry(name: "Apple Mail", scheme: "message://", symbol: "envelope", category: .mail),
        Entry(name: "Superhuman", scheme: "superhuman://", symbol: "envelope", category: .mail),
        Entry(name: "HEY", scheme: "hey://", symbol: "envelope", category: .mail),
        // AI & chat
        Entry(name: "ChatGPT", scheme: "chatgpt://", symbol: "sparkles", category: .ai),
        Entry(name: "Claude", scheme: "claude://", symbol: "sparkles", category: .ai),
        Entry(name: "Gemini", scheme: "gemini://", symbol: "sparkles", category: .ai),
        Entry(name: "Grok", scheme: "grok://", symbol: "sparkles", category: .ai),
        Entry(name: "Perplexity", scheme: "perplexity://", symbol: "sparkles", category: .ai),
        Entry(name: "Copilot", scheme: "ms-copilot://", symbol: "sparkles", category: .ai),
        Entry(name: "DeepSeek", scheme: "deepseek://", symbol: "sparkles", category: .ai),
        Entry(name: "Meta AI", scheme: "metaai://", symbol: "sparkles", category: .ai),
        Entry(name: "Character.AI", scheme: "characterai://", symbol: "sparkles", category: .ai),
        Entry(name: "Replika", scheme: "replika://", symbol: "sparkles", category: .ai),
        // News & reading
        Entry(name: "Apple News", scheme: "applenews://", symbol: "newspaper", category: .news),
        Entry(name: "Substack", scheme: "substack://", symbol: "envelope.open", category: .news),
        Entry(name: "Medium", scheme: "medium://", symbol: "text.justify.left", category: .news),
        Entry(name: "Pocket", scheme: "pocket://", symbol: "newspaper", category: .news),
        Entry(name: "NYT", scheme: "nytimes://", symbol: "newspaper", category: .news),
        Entry(name: "BBC News", scheme: "bbcnews://", symbol: "newspaper", category: .news),
        Entry(name: "Flipboard", scheme: "flipboard://", symbol: "newspaper", category: .news),
        Entry(name: "Feedly", scheme: "feedly://", symbol: "newspaper", category: .news),
        Entry(name: "Kindle", scheme: "kindle://", symbol: "newspaper", category: .news),
        Entry(name: "Wikipedia", scheme: "wikipedia://", symbol: "newspaper", category: .news),
        Entry(name: "Washington Post", scheme: "washingtonpost://", symbol: "newspaper", category: .news),
        Entry(name: "The Guardian", scheme: "guardian://", symbol: "newspaper", category: .news),
        Entry(name: "Libby", scheme: "libby://", symbol: "newspaper", category: .news),
        Entry(name: "Google News", scheme: "googlenews://", symbol: "newspaper", category: .news),
        // Games
        Entry(name: "Clash of Clans", scheme: "clashofclans://", symbol: "gamecontroller", category: .games),
        Entry(name: "Words with Friends", scheme: "WordsWithFriends3://", symbol: "gamecontroller", category: .games),
        Entry(name: "Roblox", scheme: "roblox://", symbol: "gamecontroller", category: .games),
        Entry(name: "Minecraft", scheme: "minecraft://", symbol: "gamecontroller", category: .games),
        Entry(name: "Candy Crush Saga", scheme: "candycrushsaga://", symbol: "gamecontroller", category: .games),
        Entry(name: "Royal Match", scheme: "royalmatch://", symbol: "gamecontroller", category: .games),
        Entry(name: "Monopoly Go", scheme: "monopolygo://", symbol: "gamecontroller", category: .games),
        Entry(name: "Coin Master", scheme: "coinmaster://", symbol: "gamecontroller", category: .games),
        Entry(name: "Gardenscapes", scheme: "gardenscapes://", symbol: "gamecontroller", category: .games),
        Entry(name: "Homescapes", scheme: "homescapes://", symbol: "gamecontroller", category: .games),
        Entry(name: "Toon Blast", scheme: "toonblast://", symbol: "gamecontroller", category: .games),
        Entry(name: "Township", scheme: "township://", symbol: "gamecontroller", category: .games),
        Entry(name: "Hay Day", scheme: "hayday://", symbol: "gamecontroller", category: .games),
        Entry(name: "Clash Royale", scheme: "clashroyale://", symbol: "gamecontroller", category: .games),
        Entry(name: "Brawl Stars", scheme: "brawlstars://", symbol: "gamecontroller", category: .games),
        Entry(name: "Pokémon GO", scheme: "pokemongo://", symbol: "gamecontroller", category: .games),
        Entry(name: "Genshin Impact", scheme: "genshinimpact://", symbol: "gamecontroller", category: .games),
        Entry(name: "Honkai Star Rail", scheme: "honkaistarrail://", symbol: "gamecontroller", category: .games),
        Entry(name: "Marvel Snap", scheme: "marvelsnap://", symbol: "gamecontroller", category: .games),
        Entry(name: "Dice Dreams", scheme: "dicedreams://", symbol: "gamecontroller", category: .games),
        Entry(name: "Solitaire Grand Harvest", scheme: "solitairegrandharvest://", symbol: "gamecontroller", category: .games),
        Entry(name: "Bingo Blitz", scheme: "bingoblitz://", symbol: "gamecontroller", category: .games),
        Entry(name: "8 Ball Pool", scheme: "eightballpool://", symbol: "gamecontroller", category: .games),
        Entry(name: "Chess.com", scheme: "chesscom://", symbol: "gamecontroller", category: .games),
        Entry(name: "NYT Games", scheme: "nytxwd://", symbol: "gamecontroller", category: .games),
        Entry(name: "Subway Surfers", scheme: "subwaysurfers://", symbol: "gamecontroller", category: .games),
        Entry(name: "Fortnite", scheme: "fortnite://", symbol: "gamecontroller", category: .games),
        Entry(name: "Call of Duty Mobile", scheme: "codmobile://", symbol: "gamecontroller", category: .games),
        Entry(name: "PUBG Mobile", scheme: "pubgmobile://", symbol: "gamecontroller", category: .games),
        Entry(name: "Free Fire", scheme: "freefire://", symbol: "gamecontroller", category: .games),
        Entry(name: "Among Us", scheme: "amongus://", symbol: "gamecontroller", category: .games),
        // Shopping
        Entry(name: "Amazon", scheme: "com.amazon.mobile.shopping://", symbol: "cart", category: .shopping),
        Entry(name: "eBay", scheme: "ebay://", symbol: "tag", category: .shopping),
        Entry(name: "Temu", scheme: "temu://", symbol: "bag", category: .shopping),
        Entry(name: "Shein", scheme: "shein://", symbol: "bag.fill", category: .shopping),
        Entry(name: "Walmart", scheme: "walmart://", symbol: "cart", category: .shopping),
        Entry(name: "Etsy", scheme: "etsy://", symbol: "cart", category: .shopping),
        Entry(name: "Target", scheme: "target://", symbol: "cart", category: .shopping),
        Entry(name: "AliExpress", scheme: "aliexpress://", symbol: "cart", category: .shopping),
        Entry(name: "Poshmark", scheme: "poshmark://", symbol: "cart", category: .shopping),
        Entry(name: "Depop", scheme: "depop://", symbol: "cart", category: .shopping),
        Entry(name: "Vinted", scheme: "vinted://", symbol: "cart", category: .shopping),
        Entry(name: "Mercari", scheme: "mercari://", symbol: "cart", category: .shopping),
        Entry(name: "StockX", scheme: "stockx://", symbol: "cart", category: .shopping),
        // Finance & trading
        Entry(name: "Venmo", scheme: "venmo://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "PayPal", scheme: "paypal://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Cash App", scheme: "squarecash://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Coinbase", scheme: "com.coinbase.consumer://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Robinhood", scheme: "robinhood://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Revolut", scheme: "revolut://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Binance", scheme: "binance://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Crypto.com", scheme: "cryptocom://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Webull", scheme: "webull://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "E*TRADE", scheme: "etrade://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Fidelity", scheme: "fidelity://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Monzo", scheme: "monzo://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        // Sports
        Entry(name: "ESPN", scheme: "sportscenter://", symbol: "sportscourt", category: .sports),
        Entry(name: "NBA", scheme: "nba://", symbol: "sportscourt", category: .sports),
        Entry(name: "NFL", scheme: "nfl://", symbol: "sportscourt", category: .sports),
        Entry(name: "The Athletic", scheme: "theathletic://", symbol: "sportscourt", category: .sports),
        Entry(name: "Bleacher Report", scheme: "bleacherreport://", symbol: "sportscourt", category: .sports),
        Entry(name: "Sofascore", scheme: "sofascore://", symbol: "sportscourt", category: .sports),
        Entry(name: "FotMob", scheme: "fotmob://", symbol: "sportscourt", category: .sports),
        Entry(name: "theScore", scheme: "thescore://", symbol: "sportscourt", category: .sports),
        // Gambling & prediction
        Entry(name: "DraftKings", scheme: "draftkings://", symbol: "dice", category: .gambling),
        Entry(name: "FanDuel", scheme: "fanduel://", symbol: "dice", category: .gambling),
        Entry(name: "bet365", scheme: "bet365://", symbol: "dice", category: .gambling),
        Entry(name: "Stake", scheme: "stake://", symbol: "dice", category: .gambling),
        Entry(name: "BetMGM", scheme: "betmgm://", symbol: "dice", category: .gambling),
        Entry(name: "Caesars", scheme: "caesars://", symbol: "dice", category: .gambling),
        Entry(name: "ESPN Bet", scheme: "espnbet://", symbol: "dice", category: .gambling),
        Entry(name: "Fanatics", scheme: "fanatics://", symbol: "dice", category: .gambling),
        Entry(name: "PrizePicks", scheme: "prizepicks://", symbol: "dice", category: .gambling),
        Entry(name: "Underdog", scheme: "underdog://", symbol: "dice", category: .gambling),
        Entry(name: "Sleeper", scheme: "sleeper://", symbol: "dice", category: .gambling),
        Entry(name: "Polymarket", scheme: "polymarket://", symbol: "dice", category: .gambling),
        Entry(name: "Kalshi", scheme: "kalshi://", symbol: "dice", category: .gambling),
        // Dating
        Entry(name: "Tinder", scheme: "tinder://", symbol: "flame", category: .dating),
        Entry(name: "Hinge", scheme: "hinge://", symbol: "heart", category: .dating),
        Entry(name: "Bumble", scheme: "bumble://", symbol: "heart.circle", category: .dating),
        Entry(name: "Grindr", scheme: "grindr://", symbol: "heart", category: .dating),
        Entry(name: "OkCupid", scheme: "okcupid://", symbol: "heart", category: .dating),
        Entry(name: "Match", scheme: "match://", symbol: "heart", category: .dating),
        Entry(name: "Feeld", scheme: "feeld://", symbol: "heart", category: .dating),
        Entry(name: "Raya", scheme: "raya://", symbol: "heart", category: .dating),
        Entry(name: "Coffee Meets Bagel", scheme: "coffeemeetsbagel://", symbol: "heart", category: .dating),
        Entry(name: "Happn", scheme: "happn://", symbol: "heart", category: .dating),
        Entry(name: "Scruff", scheme: "scruff://", symbol: "heart", category: .dating),
        // Habit & streak
        Entry(name: "Duolingo", scheme: "duolingo://", symbol: "flame", category: .habit),
        Entry(name: "Strava", scheme: "strava://", symbol: "flame", category: .habit),
        Entry(name: "MyFitnessPal", scheme: "mfp://", symbol: "flame", category: .habit),
        Entry(name: "Apple Fitness", scheme: "fitnessapp://", symbol: "flame", category: .habit),
        Entry(name: "Finch", scheme: "finch://", symbol: "flame", category: .habit),
        // Food delivery
        Entry(name: "DoorDash", scheme: "doordash://", symbol: "bag", category: .delivery),
        Entry(name: "Uber Eats", scheme: "ubereats://", symbol: "bag", category: .delivery),
        Entry(name: "Deliveroo", scheme: "deliveroo://", symbol: "bag", category: .delivery),
        Entry(name: "Instacart", scheme: "instacart://", symbol: "bag", category: .delivery),
        Entry(name: "Just Eat", scheme: "justeat://", symbol: "bag", category: .delivery),
        // Browsing & lurking
        Entry(name: "Zillow", scheme: "zillow://", symbol: "house", category: .browsing),
        Entry(name: "Redfin", scheme: "redfin://", symbol: "house", category: .browsing),
        Entry(name: "Rightmove", scheme: "rightmove://", symbol: "house", category: .browsing),
        Entry(name: "Autotrader", scheme: "autotrader://", symbol: "house", category: .browsing),
    ]

    /// Known apps grouped by category, in category order — for the add-app picker.
    static var grouped: [(category: Category, entries: [Entry])] {
        Category.allCases.compactMap { cat in
            let entries = known.filter { $0.category == cat }
            return entries.isEmpty ? nil : (cat, entries)
        }
    }

    /// Normalize a scheme like "myapp" → "myapp://".
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "\(trimmed)://"
    }
}
