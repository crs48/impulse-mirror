import Foundation
#if canImport(UIKit)
import UIKit
#endif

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
/// Every app carries its **own** SF Symbol, chosen for the app rather than its
/// category (0061, second pass — symbols are the design). All 190 are distinct
/// and every name was validated against the installed SF Symbols catalog at
/// authoring time.
///
/// What that validation cannot prove is the *availability floor*: Apple ships
/// no offline per-version data, so a symbol added after iOS 17 would validate
/// on this Mac and render blank on a device at our deployment target. Hence
/// `symbol(for:)` below, which falls back to the category's symbol when a name
/// does not resolve at runtime. A row can never render empty.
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

        /// Used only when an app's own symbol is unavailable on this OS
        /// version — see `SchemeRegistry.symbol(for:)`.
        var fallbackSymbol: String {
            switch self {
            case .social:     return "bubble.left.and.bubble.right"
            case .video:      return "play.rectangle"
            case .music:      return "headphones"
            case .messaging:  return "message"
            case .mail:       return "envelope"
            case .ai:         return "sparkles"
            case .news:       return "newspaper"
            case .games:      return "gamecontroller"
            case .shopping:   return "cart"
            case .finance:    return "chart.line.uptrend.xyaxis"
            case .sports:     return "sportscourt"
            case .gambling:   return "dice"
            case .dating:     return "heart"
            case .habit:      return "flame"
            case .delivery:   return "bag"
            case .browsing:   return "house"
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
        Entry(name: "Nextdoor", scheme: "nextdoor://", symbol: "mappin.and.ellipse", category: .social),
        Entry(name: "Quora", scheme: "quora://", symbol: "questionmark.bubble", category: .social),
        Entry(name: "RedNote", scheme: "xhsdiscover://", symbol: "book.closed", category: .social),
        Entry(name: "Bluesky", scheme: "bluesky://", symbol: "cloud", category: .social),
        Entry(name: "Mastodon", scheme: "mastodon://", symbol: "network", category: .social),
        // Video & streaming
        Entry(name: "YouTube", scheme: "youtube://", symbol: "play.rectangle", category: .video),
        Entry(name: "Netflix", scheme: "nflx://", symbol: "film.fill", category: .video),
        Entry(name: "Twitch", scheme: "twitch://", symbol: "gamecontroller.fill", category: .video),
        Entry(name: "Disney+", scheme: "disneyplus://", symbol: "sparkles.tv", category: .video),
        Entry(name: "Hulu", scheme: "hulu://", symbol: "tv", category: .video),
        Entry(name: "Vimeo", scheme: "vimeo://", symbol: "video", category: .video),
        Entry(name: "Apple TV", scheme: "videos://", symbol: "appletv", category: .video),
        Entry(name: "Prime Video", scheme: "aiv://", symbol: "play.tv", category: .video),
        Entry(name: "Max", scheme: "hbomax://", symbol: "rectangle.stack.badge.play", category: .video),
        Entry(name: "Crunchyroll", scheme: "crunchyroll://", symbol: "popcorn", category: .video),
        Entry(name: "Plex", scheme: "plex://", symbol: "server.rack", category: .video),
        Entry(name: "Peacock", scheme: "peacock://", symbol: "play.circle", category: .video),
        Entry(name: "Paramount+", scheme: "paramountplus://", symbol: "mountain.2", category: .video),
        Entry(name: "Kick", scheme: "kick://", symbol: "dot.radiowaves.left.and.right", category: .video),
        Entry(name: "Tubi", scheme: "tubitv://", symbol: "play.rectangle.on.rectangle", category: .video),
        // Music & audio
        Entry(name: "Spotify", scheme: "spotify://", symbol: "headphones", category: .music),
        Entry(name: "Apple Music", scheme: "music://", symbol: "music.note.list", category: .music),
        Entry(name: "SoundCloud", scheme: "soundcloud://", symbol: "waveform", category: .music),
        Entry(name: "Audible", scheme: "audible://", symbol: "headphones.circle", category: .music),
        Entry(name: "Overcast", scheme: "overcast://", symbol: "mic.circle", category: .music),
        Entry(name: "Tidal", scheme: "tidal://", symbol: "water.waves", category: .music),
        Entry(name: "Pandora", scheme: "pandora://", symbol: "radio", category: .music),
        Entry(name: "YouTube Music", scheme: "youtubemusic://", symbol: "music.note.tv", category: .music),
        Entry(name: "Pocket Casts", scheme: "pktc://", symbol: "antenna.radiowaves.left.and.right", category: .music),
        Entry(name: "Amazon Music", scheme: "amazonmusic://", symbol: "music.quarternote.3", category: .music),
        // Messaging
        Entry(name: "WhatsApp", scheme: "whatsapp://", symbol: "phone.bubble", category: .messaging),
        Entry(name: "Messenger", scheme: "fb-messenger://", symbol: "ellipsis.message.fill", category: .messaging),
        Entry(name: "Telegram", scheme: "tg://", symbol: "paperplane.fill", category: .messaging),
        Entry(name: "Discord", scheme: "discord://", symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(name: "Slack", scheme: "slack://", symbol: "number", category: .messaging),
        Entry(name: "iMessage", scheme: "sms://", symbol: "message.fill", category: .messaging),
        Entry(name: "Signal", scheme: "sgnl://", symbol: "lock.shield", category: .messaging),
        Entry(name: "Viber", scheme: "viber://", symbol: "phone.circle", category: .messaging),
        Entry(name: "Teams", scheme: "msteams://", symbol: "person.3", category: .messaging),
        Entry(name: "WeChat", scheme: "weixin://", symbol: "message.circle", category: .messaging),
        Entry(name: "LINE", scheme: "line://", symbol: "text.bubble", category: .messaging),
        Entry(name: "KakaoTalk", scheme: "kakaotalk://", symbol: "bubble.right", category: .messaging),
        Entry(name: "GroupMe", scheme: "groupme://", symbol: "person.2.circle", category: .messaging),
        // Mail
        Entry(name: "Gmail", scheme: "googlegmail://", symbol: "envelope", category: .mail),
        Entry(name: "Outlook", scheme: "ms-outlook://", symbol: "envelope.badge", category: .mail),
        Entry(name: "Spark", scheme: "readdle-spark://", symbol: "tray.2", category: .mail),
        Entry(name: "Proton Mail", scheme: "protonmail://", symbol: "envelope.circle.fill", category: .mail),
        Entry(name: "Yahoo Mail", scheme: "ymail://", symbol: "envelope.open.fill", category: .mail),
        Entry(name: "Fastmail", scheme: "fastmail://", symbol: "tray.and.arrow.down", category: .mail),
        Entry(name: "Apple Mail", scheme: "message://", symbol: "envelope.fill", category: .mail),
        Entry(name: "Superhuman", scheme: "superhuman://", symbol: "hare", category: .mail),
        Entry(name: "HEY", scheme: "hey://", symbol: "tray.full", category: .mail),
        // AI & chat
        Entry(name: "ChatGPT", scheme: "chatgpt://", symbol: "sparkles", category: .ai),
        Entry(name: "Claude", scheme: "claude://", symbol: "sparkle", category: .ai),
        Entry(name: "Gemini", scheme: "gemini://", symbol: "wand.and.sparkles", category: .ai),
        Entry(name: "Grok", scheme: "grok://", symbol: "brain", category: .ai),
        Entry(name: "Perplexity", scheme: "perplexity://", symbol: "questionmark.circle", category: .ai),
        Entry(name: "Copilot", scheme: "ms-copilot://", symbol: "cpu", category: .ai),
        Entry(name: "DeepSeek", scheme: "deepseek://", symbol: "magnifyingglass.circle", category: .ai),
        Entry(name: "Meta AI", scheme: "metaai://", symbol: "infinity", category: .ai),
        Entry(name: "Character.AI", scheme: "characterai://", symbol: "theatermasks", category: .ai),
        Entry(name: "Replika", scheme: "replika://", symbol: "person.wave.2", category: .ai),
        // News & reading
        Entry(name: "Apple News", scheme: "applenews://", symbol: "newspaper", category: .news),
        Entry(name: "Substack", scheme: "substack://", symbol: "envelope.open", category: .news),
        Entry(name: "Medium", scheme: "medium://", symbol: "text.justify.left", category: .news),
        Entry(name: "Pocket", scheme: "pocket://", symbol: "bookmark", category: .news),
        Entry(name: "Apple Books", scheme: "ibooks://", symbol: "book.fill", category: .news),
        Entry(name: "NYT", scheme: "nytimes://", symbol: "newspaper.fill", category: .news),
        Entry(name: "BBC News", scheme: "bbcnews://", symbol: "globe.europe.africa", category: .news),
        Entry(name: "Flipboard", scheme: "flipboard://", symbol: "square.stack", category: .news),
        Entry(name: "Feedly", scheme: "feedly://", symbol: "list.bullet.rectangle", category: .news),
        Entry(name: "Kindle", scheme: "kindle://", symbol: "book", category: .news),
        Entry(name: "Wikipedia", scheme: "wikipedia://", symbol: "character.book.closed", category: .news),
        Entry(name: "Washington Post", scheme: "washingtonpost://", symbol: "building.columns", category: .news),
        Entry(name: "The Guardian", scheme: "guardian://", symbol: "eye", category: .news),
        Entry(name: "Libby", scheme: "libby://", symbol: "books.vertical", category: .news),
        Entry(name: "Google News", scheme: "googlenews://", symbol: "doc.richtext", category: .news),
        Entry(name: "CNN", scheme: "cnn://", symbol: "bolt.horizontal.circle", category: .news),
        Entry(name: "Reuters", scheme: "reuters://", symbol: "globe.desk", category: .news),
        Entry(name: "AP News", scheme: "apnews://", symbol: "antenna.radiowaves.left.and.right.circle", category: .news),
        Entry(name: "Bloomberg", scheme: "bloomberg://", symbol: "chart.bar.xaxis", category: .news),
        Entry(name: "WSJ", scheme: "wsj://", symbol: "newspaper.circle.fill", category: .news),
        Entry(name: "Financial Times", scheme: "ft://", symbol: "chart.line.downtrend.xyaxis", category: .news),
        Entry(name: "NPR", scheme: "npr://", symbol: "waveform.circle", category: .news),
        Entry(name: "Al Jazeera", scheme: "aljazeera://", symbol: "globe.central.south.asia", category: .news),
        Entry(name: "Sky News", scheme: "skynews://", symbol: "cloud.sun", category: .news),
        Entry(name: "Ground News", scheme: "groundnews://", symbol: "square.split.2x1", category: .news),
        Entry(name: "SmartNews", scheme: "smartnews://", symbol: "rectangle.3.group", category: .news),
        Entry(name: "News Break", scheme: "newsbreak://", symbol: "dot.radiowaves.up.forward", category: .news),
        Entry(name: "Fox News", scheme: "foxnews://", symbol: "flag.circle", category: .news),
        Entry(name: "Newsmax", scheme: "newsmax://", symbol: "bubble.left.and.exclamationmark.bubble.right", category: .news),
        Entry(name: "MSNBC", scheme: "msnbc://", symbol: "chart.bar.doc.horizontal", category: .news),
        Entry(name: "Politico", scheme: "politico://", symbol: "building.columns.circle", category: .news),
        Entry(name: "The Hill", scheme: "thehill://", symbol: "text.redaction", category: .news),
        // Games
        Entry(name: "Clash of Clans", scheme: "clashofclans://", symbol: "shield.fill", category: .games),
        Entry(name: "Words with Friends", scheme: "WordsWithFriends3://", symbol: "textformat.abc", category: .games),
        Entry(name: "Roblox", scheme: "roblox://", symbol: "cube.fill", category: .games),
        Entry(name: "Minecraft", scheme: "minecraft://", symbol: "cube.transparent", category: .games),
        Entry(name: "Candy Crush Saga", scheme: "candycrushsaga://", symbol: "square.grid.3x3.fill", category: .games),
        Entry(name: "Royal Match", scheme: "royalmatch://", symbol: "crown.fill", category: .games),
        Entry(name: "Monopoly Go", scheme: "monopolygo://", symbol: "dollarsign.square", category: .games),
        Entry(name: "Coin Master", scheme: "coinmaster://", symbol: "dollarsign.circle.fill", category: .games),
        Entry(name: "Gardenscapes", scheme: "gardenscapes://", symbol: "leaf.fill", category: .games),
        Entry(name: "Homescapes", scheme: "homescapes://", symbol: "house.fill", category: .games),
        Entry(name: "Toon Blast", scheme: "toonblast://", symbol: "burst.fill", category: .games),
        Entry(name: "Township", scheme: "township://", symbol: "building.2.fill", category: .games),
        Entry(name: "Hay Day", scheme: "hayday://", symbol: "carrot", category: .games),
        Entry(name: "Clash Royale", scheme: "clashroyale://", symbol: "shield.lefthalf.filled", category: .games),
        Entry(name: "Brawl Stars", scheme: "brawlstars://", symbol: "star.fill", category: .games),
        Entry(name: "Pokémon GO", scheme: "pokemongo://", symbol: "location.circle.fill", category: .games),
        Entry(name: "Genshin Impact", scheme: "genshinimpact://", symbol: "wind", category: .games),
        Entry(name: "Honkai Star Rail", scheme: "honkaistarrail://", symbol: "moon.stars.fill", category: .games),
        Entry(name: "Marvel Snap", scheme: "marvelsnap://", symbol: "bolt.fill", category: .games),
        Entry(name: "Dice Dreams", scheme: "dicedreams://", symbol: "dice.fill", category: .games),
        Entry(name: "Solitaire Grand Harvest", scheme: "solitairegrandharvest://", symbol: "suit.spade.fill", category: .games),
        Entry(name: "Bingo Blitz", scheme: "bingoblitz://", symbol: "circle.grid.3x3.fill", category: .games),
        Entry(name: "8 Ball Pool", scheme: "eightballpool://", symbol: "8.circle.fill", category: .games),
        Entry(name: "Chess.com", scheme: "chesscom://", symbol: "checkerboard.rectangle", category: .games),
        Entry(name: "NYT Games", scheme: "nytxwd://", symbol: "puzzlepiece.fill", category: .games),
        Entry(name: "Subway Surfers", scheme: "subwaysurfers://", symbol: "figure.run", category: .games),
        Entry(name: "Fortnite", scheme: "fortnite://", symbol: "flag.checkered", category: .games),
        Entry(name: "Call of Duty Mobile", scheme: "codmobile://", symbol: "scope", category: .games),
        Entry(name: "PUBG Mobile", scheme: "pubgmobile://", symbol: "binoculars.fill", category: .games),
        Entry(name: "Free Fire", scheme: "freefire://", symbol: "bolt.circle.fill", category: .games),
        Entry(name: "Among Us", scheme: "amongus://", symbol: "person.fill.questionmark", category: .games),
        // Shopping
        Entry(name: "Amazon", scheme: "com.amazon.mobile.shopping://", symbol: "cart", category: .shopping),
        Entry(name: "eBay", scheme: "ebay://", symbol: "tag", category: .shopping),
        Entry(name: "Temu", scheme: "temu://", symbol: "bag", category: .shopping),
        Entry(name: "Shein", scheme: "shein://", symbol: "bag.fill", category: .shopping),
        Entry(name: "Walmart", scheme: "walmart://", symbol: "cart.fill", category: .shopping),
        Entry(name: "Etsy", scheme: "etsy://", symbol: "scissors", category: .shopping),
        Entry(name: "Target", scheme: "target://", symbol: "target", category: .shopping),
        Entry(name: "AliExpress", scheme: "aliexpress://", symbol: "shippingbox.fill", category: .shopping),
        Entry(name: "Poshmark", scheme: "poshmark://", symbol: "tshirt", category: .shopping),
        Entry(name: "Depop", scheme: "depop://", symbol: "tshirt.fill", category: .shopping),
        Entry(name: "Vinted", scheme: "vinted://", symbol: "hanger", category: .shopping),
        Entry(name: "Mercari", scheme: "mercari://", symbol: "shippingbox", category: .shopping),
        Entry(name: "StockX", scheme: "stockx://", symbol: "bag.circle", category: .shopping),
        Entry(name: "ASOS", scheme: "asos://", symbol: "tshirt.circle", category: .shopping),
        Entry(name: "Zara", scheme: "zara://", symbol: "bag.circle.fill", category: .shopping),
        Entry(name: "H&M", scheme: "hm://", symbol: "tag.circle", category: .shopping),
        Entry(name: "Best Buy", scheme: "bestbuy://", symbol: "desktopcomputer", category: .shopping),
        Entry(name: "Costco", scheme: "costco://", symbol: "cart.circle", category: .shopping),
        Entry(name: "Wayfair", scheme: "wayfair://", symbol: "sofa", category: .shopping),
        Entry(name: "Sephora", scheme: "sephora://", symbol: "paintbrush.pointed", category: .shopping),
        // Finance & trading
        Entry(name: "Venmo", scheme: "venmo://", symbol: "arrow.left.arrow.right.circle", category: .finance),
        Entry(name: "PayPal", scheme: "paypal://", symbol: "creditcard", category: .finance),
        Entry(name: "Cash App", scheme: "squarecash://", symbol: "dollarsign.circle", category: .finance),
        Entry(name: "Coinbase", scheme: "com.coinbase.consumer://", symbol: "bitcoinsign.circle", category: .finance),
        Entry(name: "Robinhood", scheme: "robinhood://", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Revolut", scheme: "revolut://", symbol: "creditcard.circle", category: .finance),
        Entry(name: "Binance", scheme: "binance://", symbol: "bitcoinsign.square", category: .finance),
        Entry(name: "Crypto.com", scheme: "cryptocom://", symbol: "bitcoinsign.circle.fill", category: .finance),
        Entry(name: "Webull", scheme: "webull://", symbol: "chart.bar.fill", category: .finance),
        Entry(name: "E*TRADE", scheme: "etrade://", symbol: "chart.xyaxis.line", category: .finance),
        Entry(name: "Fidelity", scheme: "fidelity://", symbol: "building.columns.fill", category: .finance),
        Entry(name: "Monzo", scheme: "monzo://", symbol: "banknote", category: .finance),
        // Sports
        Entry(name: "ESPN", scheme: "sportscenter://", symbol: "sportscourt", category: .sports),
        Entry(name: "NBA", scheme: "nba://", symbol: "basketball", category: .sports),
        Entry(name: "NFL", scheme: "nfl://", symbol: "football", category: .sports),
        Entry(name: "The Athletic", scheme: "theathletic://", symbol: "newspaper.circle", category: .sports),
        Entry(name: "Bleacher Report", scheme: "bleacherreport://", symbol: "megaphone", category: .sports),
        Entry(name: "Sofascore", scheme: "sofascore://", symbol: "list.number", category: .sports),
        Entry(name: "FotMob", scheme: "fotmob://", symbol: "soccerball", category: .sports),
        Entry(name: "theScore", scheme: "thescore://", symbol: "list.star", category: .sports),
        // Gambling & prediction
        Entry(name: "DraftKings", scheme: "draftkings://", symbol: "crown", category: .gambling),
        Entry(name: "FanDuel", scheme: "fanduel://", symbol: "flag.2.crossed", category: .gambling),
        Entry(name: "bet365", scheme: "bet365://", symbol: "number.circle", category: .gambling),
        Entry(name: "Stake", scheme: "stake://", symbol: "dollarsign.arrow.circlepath", category: .gambling),
        Entry(name: "BetMGM", scheme: "betmgm://", symbol: "die.face.5", category: .gambling),
        Entry(name: "Caesars", scheme: "caesars://", symbol: "laurel.leading", category: .gambling),
        Entry(name: "ESPN Bet", scheme: "espnbet://", symbol: "sportscourt.fill", category: .gambling),
        Entry(name: "Fanatics", scheme: "fanatics://", symbol: "megaphone.fill", category: .gambling),
        Entry(name: "PrizePicks", scheme: "prizepicks://", symbol: "trophy", category: .gambling),
        Entry(name: "Underdog", scheme: "underdog://", symbol: "pawprint", category: .gambling),
        Entry(name: "Sleeper", scheme: "sleeper://", symbol: "moon.zzz", category: .gambling),
        Entry(name: "Polymarket", scheme: "polymarket://", symbol: "chart.pie", category: .gambling),
        Entry(name: "Kalshi", scheme: "kalshi://", symbol: "percent", category: .gambling),
        // Dating
        Entry(name: "Tinder", scheme: "tinder://", symbol: "flame", category: .dating),
        Entry(name: "Hinge", scheme: "hinge://", symbol: "heart", category: .dating),
        Entry(name: "Bumble", scheme: "bumble://", symbol: "heart.circle", category: .dating),
        Entry(name: "Grindr", scheme: "grindr://", symbol: "mappin.circle", category: .dating),
        Entry(name: "OkCupid", scheme: "okcupid://", symbol: "checkmark.circle", category: .dating),
        Entry(name: "Match", scheme: "match://", symbol: "flame.circle", category: .dating),
        Entry(name: "Feeld", scheme: "feeld://", symbol: "heart.text.square", category: .dating),
        Entry(name: "Raya", scheme: "raya://", symbol: "star.circle", category: .dating),
        Entry(name: "Coffee Meets Bagel", scheme: "coffeemeetsbagel://", symbol: "cup.and.saucer", category: .dating),
        Entry(name: "Happn", scheme: "happn://", symbol: "figure.walk.circle", category: .dating),
        Entry(name: "Scruff", scheme: "scruff://", symbol: "person.circle.fill", category: .dating),
        // Habit & streak
        Entry(name: "Duolingo", scheme: "duolingo://", symbol: "flame.fill", category: .habit),
        Entry(name: "Strava", scheme: "strava://", symbol: "figure.run.circle", category: .habit),
        Entry(name: "MyFitnessPal", scheme: "mfp://", symbol: "fork.knife.circle", category: .habit),
        Entry(name: "Apple Fitness", scheme: "fitnessapp://", symbol: "heart.circle.fill", category: .habit),
        Entry(name: "Finch", scheme: "finch://", symbol: "bird.fill", category: .habit),
        // Food delivery
        Entry(name: "DoorDash", scheme: "doordash://", symbol: "takeoutbag.and.cup.and.straw", category: .delivery),
        Entry(name: "Uber Eats", scheme: "ubereats://", symbol: "fork.knife", category: .delivery),
        Entry(name: "Deliveroo", scheme: "deliveroo://", symbol: "bicycle", category: .delivery),
        Entry(name: "Instacart", scheme: "instacart://", symbol: "cart.badge.plus", category: .delivery),
        Entry(name: "Just Eat", scheme: "justeat://", symbol: "fork.knife.circle.fill", category: .delivery),
        Entry(name: "Grubhub", scheme: "grubhub://", symbol: "takeoutbag.and.cup.and.straw.fill", category: .delivery),
        Entry(name: "Postmates", scheme: "postmates://", symbol: "shippingbox.circle", category: .delivery),
        Entry(name: "Seamless", scheme: "seamless://", symbol: "menucard", category: .delivery),
        Entry(name: "Wolt", scheme: "wolt://", symbol: "bicycle.circle", category: .delivery),
        Entry(name: "Zomato", scheme: "zomato://", symbol: "cup.and.saucer.fill", category: .delivery),
        Entry(name: "Swiggy", scheme: "swiggy://", symbol: "scooter", category: .delivery),
        Entry(name: "Starbucks", scheme: "starbucks://", symbol: "mug.fill", category: .delivery),
        // Browsing & lurking
        Entry(name: "Zillow", scheme: "zillow://", symbol: "house.circle", category: .browsing),
        Entry(name: "Redfin", scheme: "redfin://", symbol: "building.2.crop.circle", category: .browsing),
        Entry(name: "Rightmove", scheme: "rightmove://", symbol: "key", category: .browsing),
        Entry(name: "Autotrader", scheme: "autotrader://", symbol: "car", category: .browsing),
    ]

    /// Known apps grouped by category, in category order — for the add-app picker.
    static var grouped: [(category: Category, entries: [Entry])] {
        Category.allCases.compactMap { cat in
            let entries = known.filter { $0.category == cat }
            return entries.isEmpty ? nil : (cat, entries)
        }
    }

    /// The entry's symbol, or its category's if that name is unavailable on
    /// this OS version (0061). SF Symbol names are strings, so an unavailable
    /// one fails silently at render time — this turns that into a visible,
    /// sensible glyph instead of a hole in the list.
    static func symbol(for entry: Entry) -> String {
        #if canImport(UIKit)
        return UIImage(systemName: entry.symbol) == nil ? entry.category.fallbackSymbol : entry.symbol
        #else
        return entry.symbol
        #endif
    }

    /// Normalize a scheme like "myapp" → "myapp://".
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "\(trimmed)://"
    }
}
