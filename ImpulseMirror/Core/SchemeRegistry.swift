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
        /// version — see `SchemeRegistry.displaySymbol(_:fallback:)`.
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
        var id: String { key }
        /// The frozen, write-once wire token for this app (0089): the value stored
        /// inside users' Shortcuts automations (`TargetAppEntity.id`) and on
        /// `Target.catalogKey`. NEVER change one — a changed key silently breaks
        /// every automation bound to it, and nothing in the build can detect it
        /// (`SchemeRegistryFreezeTests` is the tripwire). A key going stale against
        /// a renamed app is correct, not a bug: it is the slug of the display name
        /// at entry-creation time, kept as a historical token ("x" may outlive
        /// whatever X is called next; that's fine).
        let key: String
        let name: String
        /// The custom scheme. Never empty: an app whose scheme nobody has
        /// confirmed is not an entry, it is a line in the wishlist below.
        /// A catalog entry is a promise that tapping "Open" opens something.
        let scheme: String
        /// The date this scheme was last seen to actually open its app on a
        /// device, or empty if it never has been.
        ///
        /// Schemes are undocumented and drift with app updates, so "we checked"
        /// is worthless without "when". The August 2026 audit found three of
        /// the thirty-three originally shipped schemes had already died —
        /// Apple News, Temu and Shein — which is what a catalog with no
        /// verification dates looks like after a year.
        let verifiedOn: String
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
        Entry(key: "instagram", name: "Instagram", scheme: "instagram://", verifiedOn: "2026-08-05", symbol: "camera", category: .social),
        Entry(key: "tiktok", name: "TikTok", scheme: "tiktok://", verifiedOn: "2026-08-05", symbol: "music.note", category: .social),
        Entry(key: "x", name: "X", scheme: "twitter://", verifiedOn: "2026-08-05", symbol: "bird", category: .social),
        Entry(key: "reddit", name: "Reddit", scheme: "reddit://", verifiedOn: "2026-08-05", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(key: "facebook", name: "Facebook", scheme: "fb://", verifiedOn: "2026-08-05", symbol: "person.2", category: .social),
        Entry(key: "threads", name: "Threads", scheme: "barcelona://", verifiedOn: "2026-08-05", symbol: "at", category: .social),
        Entry(key: "snapchat", name: "Snapchat", scheme: "snapchat://", verifiedOn: "2026-08-05", symbol: "camera.fill", category: .social),
        Entry(key: "pinterest", name: "Pinterest", scheme: "pinterest://", verifiedOn: "2026-08-05", symbol: "pin.fill", category: .social),
        Entry(key: "linkedin", name: "LinkedIn", scheme: "linkedin://", verifiedOn: "2026-08-05", symbol: "briefcase.fill", category: .social),
        Entry(key: "tumblr", name: "Tumblr", scheme: "tumblr://", verifiedOn: "2026-08-05", symbol: "text.bubble.fill", category: .social),
        Entry(key: "bereal", name: "BeReal", scheme: "bereal://", verifiedOn: "2026-08-05", symbol: "circle.circle", category: .social),
        Entry(key: "nextdoor", name: "Nextdoor", scheme: "nextdoor://", verifiedOn: "2026-08-05", symbol: "mappin.and.ellipse", category: .social),
        Entry(key: "quora", name: "Quora", scheme: "quora://", verifiedOn: "2026-08-05", symbol: "questionmark.bubble", category: .social),
        Entry(key: "rednote", name: "RedNote", scheme: "xhsdiscover://", verifiedOn: "2026-08-05", symbol: "book.closed", category: .social),
        Entry(key: "bluesky", name: "Bluesky", scheme: "bluesky://", verifiedOn: "2026-08-05", symbol: "cloud", category: .social),
        Entry(key: "mastodon", name: "Mastodon", scheme: "mastodon://", verifiedOn: "2026-08-05", symbol: "network", category: .social),
        // Video & streaming
        Entry(key: "youtube", name: "YouTube", scheme: "youtube://", verifiedOn: "2026-08-05", symbol: "play.rectangle", category: .video),
        Entry(key: "netflix", name: "Netflix", scheme: "nflx://", verifiedOn: "2026-08-05", symbol: "film.fill", category: .video),
        Entry(key: "twitch", name: "Twitch", scheme: "twitch://", verifiedOn: "2026-08-05", symbol: "gamecontroller.fill", category: .video),
        Entry(key: "disney-plus", name: "Disney+", scheme: "disneyplus://", verifiedOn: "2026-08-05", symbol: "sparkles.tv", category: .video),
        Entry(key: "hulu", name: "Hulu", scheme: "hulu://", verifiedOn: "2026-08-05", symbol: "tv", category: .video),
        Entry(key: "vimeo", name: "Vimeo", scheme: "vimeo://", verifiedOn: "2026-08-05", symbol: "video", category: .video),
        Entry(key: "apple-tv", name: "Apple TV", scheme: "videos://", verifiedOn: "2026-08-05", symbol: "appletv", category: .video),
        Entry(key: "prime-video", name: "Prime Video", scheme: "aiv://", verifiedOn: "2026-08-05", symbol: "play.tv", category: .video),
        Entry(key: "crunchyroll", name: "Crunchyroll", scheme: "crunchyroll://", verifiedOn: "2026-08-05", symbol: "popcorn", category: .video),
        Entry(key: "plex", name: "Plex", scheme: "plex://", verifiedOn: "2026-08-05", symbol: "server.rack", category: .video),
        Entry(key: "peacock", name: "Peacock", scheme: "peacock://", verifiedOn: "2026-08-05", symbol: "play.circle", category: .video),
        Entry(key: "kick", name: "Kick", scheme: "kick://", verifiedOn: "2026-08-05", symbol: "dot.radiowaves.left.and.right", category: .video),
        Entry(key: "tubi", name: "Tubi", scheme: "tubitv://", verifiedOn: "2026-08-05", symbol: "play.rectangle.on.rectangle", category: .video),
        // Music & audio
        Entry(key: "spotify", name: "Spotify", scheme: "spotify://", verifiedOn: "2026-08-05", symbol: "headphones", category: .music),
        Entry(key: "apple-music", name: "Apple Music", scheme: "music://", verifiedOn: "2026-08-05", symbol: "music.note.list", category: .music),
        Entry(key: "soundcloud", name: "SoundCloud", scheme: "soundcloud://", verifiedOn: "2026-08-05", symbol: "waveform", category: .music),
        Entry(key: "audible", name: "Audible", scheme: "audible://", verifiedOn: "2026-08-05", symbol: "headphones.circle", category: .music),
        Entry(key: "overcast", name: "Overcast", scheme: "overcast://", verifiedOn: "2026-08-05", symbol: "mic.circle", category: .music),
        Entry(key: "tidal", name: "Tidal", scheme: "tidal://", verifiedOn: "2026-08-05", symbol: "water.waves", category: .music),
        Entry(key: "pandora", name: "Pandora", scheme: "pandora://", verifiedOn: "2026-08-05", symbol: "radio", category: .music),
        Entry(key: "youtube-music", name: "YouTube Music", scheme: "youtubemusic://", verifiedOn: "2026-08-05", symbol: "music.note.tv", category: .music),
        Entry(key: "pocket-casts", name: "Pocket Casts", scheme: "pktc://", verifiedOn: "2026-08-05", symbol: "antenna.radiowaves.left.and.right", category: .music),
        // Messaging
        Entry(key: "whatsapp", name: "WhatsApp", scheme: "whatsapp://", verifiedOn: "2026-08-05", symbol: "phone.bubble", category: .messaging),
        Entry(key: "messenger", name: "Messenger", scheme: "fb-messenger://", verifiedOn: "2026-08-05", symbol: "ellipsis.message.fill", category: .messaging),
        Entry(key: "telegram", name: "Telegram", scheme: "tg://", verifiedOn: "2026-08-05", symbol: "paperplane.fill", category: .messaging),
        Entry(key: "discord", name: "Discord", scheme: "discord://", verifiedOn: "2026-08-05", symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(key: "slack", name: "Slack", scheme: "slack://", verifiedOn: "2026-08-05", symbol: "number", category: .messaging),
        Entry(key: "imessage", name: "iMessage", scheme: "sms://", verifiedOn: "2026-08-05", symbol: "message.fill", category: .messaging),
        Entry(key: "signal", name: "Signal", scheme: "sgnl://", verifiedOn: "2026-08-05", symbol: "lock.shield", category: .messaging),
        Entry(key: "viber", name: "Viber", scheme: "viber://", verifiedOn: "2026-08-05", symbol: "phone.circle", category: .messaging),
        Entry(key: "teams", name: "Teams", scheme: "msteams://", verifiedOn: "2026-08-05", symbol: "person.3", category: .messaging),
        Entry(key: "wechat", name: "WeChat", scheme: "weixin://", verifiedOn: "2026-08-05", symbol: "message.circle", category: .messaging),
        Entry(key: "groupme", name: "GroupMe", scheme: "groupme://", verifiedOn: "2026-08-05", symbol: "person.2.circle", category: .messaging),
        // Mail
        Entry(key: "gmail", name: "Gmail", scheme: "googlegmail://", verifiedOn: "2026-08-05", symbol: "envelope", category: .mail),
        Entry(key: "outlook", name: "Outlook", scheme: "ms-outlook://", verifiedOn: "2026-08-05", symbol: "envelope.badge", category: .mail),
        Entry(key: "spark", name: "Spark", scheme: "readdle-spark://", verifiedOn: "2026-08-05", symbol: "tray.2", category: .mail),
        Entry(key: "proton-mail", name: "Proton Mail", scheme: "protonmail://", verifiedOn: "2026-08-05", symbol: "envelope.circle.fill", category: .mail),
        Entry(key: "yahoo-mail", name: "Yahoo Mail", scheme: "ymail://", verifiedOn: "2026-08-05", symbol: "envelope.open.fill", category: .mail),
        Entry(key: "apple-mail", name: "Apple Mail", scheme: "message://", verifiedOn: "2026-08-05", symbol: "envelope.fill", category: .mail),
        Entry(key: "superhuman", name: "Superhuman", scheme: "superhuman://", verifiedOn: "2026-08-05", symbol: "hare", category: .mail),
        Entry(key: "hey", name: "HEY", scheme: "hey://", verifiedOn: "2026-08-05", symbol: "tray.full", category: .mail),
        // AI & chat
        Entry(key: "chatgpt", name: "ChatGPT", scheme: "chatgpt://", verifiedOn: "2026-08-05", symbol: "sparkles", category: .ai),
        Entry(key: "claude", name: "Claude", scheme: "claude://", verifiedOn: "2026-08-05", symbol: "sparkle", category: .ai),
        Entry(key: "deepseek", name: "DeepSeek", scheme: "deepseek://", verifiedOn: "2026-08-05", symbol: "magnifyingglass.circle", category: .ai),
        // Universal link, not a scheme: the IPA (ai.x.GrokApp) declares no
        // CFBundleURLSchemes, only an associated domain. The reflection view
        // opens https entries with `.universalLinksOnly`, so a missing app
        // fails into the same "we couldn't open" path as a dead scheme.
        Entry(key: "grok", name: "Grok", scheme: "https://grok.com", verifiedOn: "2026-08-06", symbol: "atom", category: .ai),
        // News & reading
        Entry(key: "substack", name: "Substack", scheme: "substack://", verifiedOn: "2026-08-05", symbol: "envelope.open", category: .news),
        Entry(key: "medium", name: "Medium", scheme: "medium://", verifiedOn: "2026-08-05", symbol: "text.justify.left", category: .news),
        Entry(key: "apple-books", name: "Apple Books", scheme: "ibooks://", verifiedOn: "2026-08-05", symbol: "book.fill", category: .news),
        Entry(key: "nyt", name: "NYT", scheme: "nytimes://", verifiedOn: "2026-08-05", symbol: "newspaper.fill", category: .news),
        Entry(key: "flipboard", name: "Flipboard", scheme: "flipboard://", verifiedOn: "2026-08-05", symbol: "square.stack", category: .news),
        Entry(key: "feedly", name: "Feedly", scheme: "feedly://", verifiedOn: "2026-08-05", symbol: "list.bullet.rectangle", category: .news),
        Entry(key: "kindle", name: "Kindle", scheme: "kindle://", verifiedOn: "2026-08-05", symbol: "book", category: .news),
        Entry(key: "wikipedia", name: "Wikipedia", scheme: "wikipedia://", verifiedOn: "2026-08-05", symbol: "character.book.closed", category: .news),
        Entry(key: "google-news", name: "Google News", scheme: "googlenews://", verifiedOn: "2026-08-05", symbol: "doc.richtext", category: .news),
        Entry(key: "cnn", name: "CNN", scheme: "cnn://", verifiedOn: "2026-08-05", symbol: "bolt.horizontal.circle", category: .news),
        Entry(key: "bloomberg", name: "Bloomberg", scheme: "bloomberg://", verifiedOn: "2026-08-05", symbol: "chart.bar.xaxis", category: .news),
        Entry(key: "al-jazeera", name: "Al Jazeera", scheme: "aljazeera://", verifiedOn: "2026-08-05", symbol: "globe.central.south.asia", category: .news),
        Entry(key: "sky-news", name: "Sky News", scheme: "skynews://", verifiedOn: "2026-08-05", symbol: "cloud.sun", category: .news),
        Entry(key: "smartnews", name: "SmartNews", scheme: "smartnews://", verifiedOn: "2026-08-05", symbol: "rectangle.3.group", category: .news),
        Entry(key: "news-break", name: "News Break", scheme: "newsbreak://", verifiedOn: "2026-08-05", symbol: "dot.radiowaves.up.forward", category: .news),
        // Games
        Entry(key: "clash-of-clans", name: "Clash of Clans", scheme: "clashofclans://", verifiedOn: "2026-08-05", symbol: "shield.fill", category: .games),
        Entry(key: "roblox", name: "Roblox", scheme: "roblox://", verifiedOn: "2026-08-05", symbol: "cube.fill", category: .games),
        Entry(key: "candy-crush-saga", name: "Candy Crush Saga", scheme: "candycrushsaga://", verifiedOn: "2026-08-05", symbol: "square.grid.3x3.fill", category: .games),
        Entry(key: "royal-match", name: "Royal Match", scheme: "royalmatch://", verifiedOn: "2026-08-05", symbol: "crown.fill", category: .games),
        Entry(key: "monopoly-go", name: "Monopoly Go", scheme: "monopolygo://", verifiedOn: "2026-08-05", symbol: "dollarsign.square", category: .games),
        Entry(key: "coin-master", name: "Coin Master", scheme: "coinmaster://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle.fill", category: .games),
        Entry(key: "homescapes", name: "Homescapes", scheme: "homescapes://", verifiedOn: "2026-08-05", symbol: "house.fill", category: .games),
        Entry(key: "toon-blast", name: "Toon Blast", scheme: "toonblast://", verifiedOn: "2026-08-05", symbol: "burst.fill", category: .games),
        Entry(key: "township", name: "Township", scheme: "township://", verifiedOn: "2026-08-05", symbol: "building.2.fill", category: .games),
        Entry(key: "hay-day", name: "Hay Day", scheme: "hayday://", verifiedOn: "2026-08-05", symbol: "carrot", category: .games),
        Entry(key: "clash-royale", name: "Clash Royale", scheme: "clashroyale://", verifiedOn: "2026-08-05", symbol: "shield.lefthalf.filled", category: .games),
        Entry(key: "brawl-stars", name: "Brawl Stars", scheme: "brawlstars://", verifiedOn: "2026-08-05", symbol: "star.fill", category: .games),
        Entry(key: "pokemon-go", name: "Pokémon GO", scheme: "pokemongo://", verifiedOn: "2026-08-05", symbol: "location.circle.fill", category: .games),
        Entry(key: "honkai-star-rail", name: "Honkai Star Rail", scheme: "honkaistarrail://", verifiedOn: "2026-08-05", symbol: "moon.stars.fill", category: .games),
        Entry(key: "marvel-snap", name: "Marvel Snap", scheme: "marvelsnap://", verifiedOn: "2026-08-05", symbol: "bolt.fill", category: .games),
        Entry(key: "bingo-blitz", name: "Bingo Blitz", scheme: "bingoblitz://", verifiedOn: "2026-08-05", symbol: "circle.grid.3x3.fill", category: .games),
        Entry(key: "subway-surfers", name: "Subway Surfers", scheme: "subwaysurfers://", verifiedOn: "2026-08-05", symbol: "figure.run", category: .games),
        Entry(key: "free-fire", name: "Free Fire", scheme: "freefire://", verifiedOn: "2026-08-05", symbol: "bolt.circle.fill", category: .games),
        Entry(key: "among-us", name: "Among Us", scheme: "amongus://", verifiedOn: "2026-08-05", symbol: "person.fill.questionmark", category: .games),
        // Shopping
        Entry(key: "amazon", name: "Amazon", scheme: "com.amazon.mobile.shopping://", verifiedOn: "2026-08-05", symbol: "cart", category: .shopping),
        Entry(key: "ebay", name: "eBay", scheme: "ebay://", verifiedOn: "2026-08-05", symbol: "tag", category: .shopping),
        Entry(key: "walmart", name: "Walmart", scheme: "walmart://", verifiedOn: "2026-08-05", symbol: "cart.fill", category: .shopping),
        Entry(key: "etsy", name: "Etsy", scheme: "etsy://", verifiedOn: "2026-08-05", symbol: "scissors", category: .shopping),
        Entry(key: "target", name: "Target", scheme: "target://", verifiedOn: "2026-08-05", symbol: "target", category: .shopping),
        Entry(key: "aliexpress", name: "AliExpress", scheme: "aliexpress://", verifiedOn: "2026-08-05", symbol: "shippingbox.fill", category: .shopping),
        Entry(key: "poshmark", name: "Poshmark", scheme: "poshmark://", verifiedOn: "2026-08-05", symbol: "tshirt", category: .shopping),
        Entry(key: "depop", name: "Depop", scheme: "depop://", verifiedOn: "2026-08-05", symbol: "tshirt.fill", category: .shopping),
        Entry(key: "stockx", name: "StockX", scheme: "stockx://", verifiedOn: "2026-08-05", symbol: "bag.circle", category: .shopping),
        Entry(key: "zara", name: "Zara", scheme: "zara://", verifiedOn: "2026-08-05", symbol: "bag.circle.fill", category: .shopping),
        Entry(key: "costco", name: "Costco", scheme: "costco://", verifiedOn: "2026-08-05", symbol: "cart.circle", category: .shopping),
        // Finance & trading
        Entry(key: "venmo", name: "Venmo", scheme: "venmo://", verifiedOn: "2026-08-05", symbol: "arrow.left.arrow.right.circle", category: .finance),
        Entry(key: "paypal", name: "PayPal", scheme: "paypal://", verifiedOn: "2026-08-05", symbol: "creditcard", category: .finance),
        Entry(key: "cash-app", name: "Cash App", scheme: "squarecash://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle", category: .finance),
        Entry(key: "coinbase", name: "Coinbase", scheme: "com.coinbase.consumer://", verifiedOn: "2026-08-05", symbol: "bitcoinsign.circle", category: .finance),
        Entry(key: "robinhood", name: "Robinhood", scheme: "robinhood://", verifiedOn: "2026-08-05", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(key: "revolut", name: "Revolut", scheme: "revolut://", verifiedOn: "2026-08-05", symbol: "creditcard.circle", category: .finance),
        Entry(key: "e-trade", name: "E*TRADE", scheme: "etrade://", verifiedOn: "2026-08-05", symbol: "chart.xyaxis.line", category: .finance),
        Entry(key: "fidelity", name: "Fidelity", scheme: "fidelity://", verifiedOn: "2026-08-05", symbol: "building.columns.fill", category: .finance),
        // Sports
        Entry(key: "espn", name: "ESPN", scheme: "sportscenter://", verifiedOn: "2026-08-05", symbol: "sportscourt", category: .sports),
        Entry(key: "the-athletic", name: "The Athletic", scheme: "theathletic://", verifiedOn: "2026-08-05", symbol: "newspaper.circle", category: .sports),
        Entry(key: "fotmob", name: "FotMob", scheme: "fotmob://", verifiedOn: "2026-08-05", symbol: "soccerball", category: .sports),
        Entry(key: "thescore", name: "theScore", scheme: "thescore://", verifiedOn: "2026-08-05", symbol: "list.star", category: .sports),
        // Gambling & prediction
        Entry(key: "sleeper", name: "Sleeper", scheme: "sleeper://", verifiedOn: "2026-08-05", symbol: "moon.zzz", category: .gambling),
        Entry(key: "polymarket", name: "Polymarket", scheme: "polymarket://", verifiedOn: "2026-08-05", symbol: "chart.pie", category: .gambling),
        Entry(key: "kalshi", name: "Kalshi", scheme: "kalshi://", verifiedOn: "2026-08-05", symbol: "percent", category: .gambling),
        // Dating
        Entry(key: "tinder", name: "Tinder", scheme: "tinder://", verifiedOn: "2026-08-05", symbol: "flame", category: .dating),
        Entry(key: "hinge", name: "Hinge", scheme: "hinge://", verifiedOn: "2026-08-05", symbol: "heart", category: .dating),
        Entry(key: "bumble", name: "Bumble", scheme: "bumble://", verifiedOn: "2026-08-05", symbol: "heart.circle", category: .dating),
        Entry(key: "grindr", name: "Grindr", scheme: "grindr://", verifiedOn: "2026-08-05", symbol: "mappin.circle", category: .dating),
        Entry(key: "okcupid", name: "OkCupid", scheme: "okcupid://", verifiedOn: "2026-08-05", symbol: "checkmark.circle", category: .dating),
        Entry(key: "feeld", name: "Feeld", scheme: "feeld://", verifiedOn: "2026-08-05", symbol: "heart.text.square", category: .dating),
        Entry(key: "raya", name: "Raya", scheme: "raya://", verifiedOn: "2026-08-05", symbol: "star.circle", category: .dating),
        // Habit & streak
        Entry(key: "duolingo", name: "Duolingo", scheme: "duolingo://", verifiedOn: "2026-08-05", symbol: "flame.fill", category: .habit),
        Entry(key: "strava", name: "Strava", scheme: "strava://", verifiedOn: "2026-08-05", symbol: "figure.run.circle", category: .habit),
        Entry(key: "myfitnesspal", name: "MyFitnessPal", scheme: "mfp://", verifiedOn: "2026-08-05", symbol: "fork.knife.circle", category: .habit),
        Entry(key: "apple-fitness", name: "Apple Fitness", scheme: "fitnessapp://", verifiedOn: "2026-08-05", symbol: "heart.circle.fill", category: .habit),
        Entry(key: "finch", name: "Finch", scheme: "finch://", verifiedOn: "2026-08-05", symbol: "bird.fill", category: .habit),
        // Food delivery
        Entry(key: "doordash", name: "DoorDash", scheme: "doordash://", verifiedOn: "2026-08-05", symbol: "takeoutbag.and.cup.and.straw", category: .delivery),
        Entry(key: "uber-eats", name: "Uber Eats", scheme: "ubereats://", verifiedOn: "2026-08-05", symbol: "fork.knife", category: .delivery),
        Entry(key: "deliveroo", name: "Deliveroo", scheme: "deliveroo://", verifiedOn: "2026-08-05", symbol: "bicycle", category: .delivery),
        Entry(key: "instacart", name: "Instacart", scheme: "instacart://", verifiedOn: "2026-08-05", symbol: "cart.badge.plus", category: .delivery),
        Entry(key: "just-eat", name: "Just Eat", scheme: "justeat://", verifiedOn: "2026-08-05", symbol: "fork.knife.circle.fill", category: .delivery),
        Entry(key: "postmates", name: "Postmates", scheme: "postmates://", verifiedOn: "2026-08-05", symbol: "shippingbox.circle", category: .delivery),
        Entry(key: "zomato", name: "Zomato", scheme: "zomato://", verifiedOn: "2026-08-05", symbol: "cup.and.saucer.fill", category: .delivery),
        Entry(key: "swiggy", name: "Swiggy", scheme: "swiggy://", verifiedOn: "2026-08-05", symbol: "scooter", category: .delivery),
        Entry(key: "starbucks", name: "Starbucks", scheme: "starbucks://", verifiedOn: "2026-08-05", symbol: "mug.fill", category: .delivery),
        // Browsing & lurking
        Entry(key: "zillow", name: "Zillow", scheme: "zillow://", verifiedOn: "2026-08-05", symbol: "house.circle", category: .browsing),
        Entry(key: "redfin", name: "Redfin", scheme: "redfin://", verifiedOn: "2026-08-05", symbol: "building.2.crop.circle", category: .browsing),
        Entry(key: "rightmove", name: "Rightmove", scheme: "rightmove://", verifiedOn: "2026-08-05", symbol: "key", category: .browsing),
    ]

    // MARK: - Wanted, once someone finds a scheme
    //
    // Apps worth mirroring whose URL scheme is not public and did not answer to
    // a name-guess on device (audit of 2026-08-05). They are here
    // rather than shipped because a catalog entry is a promise that tapping
    // "Open" opens something, and an entry with no scheme quietly is not.
    //
    // The scheme beside each name is the candidate that was TRIED AND FAILED,
    // recorded so nobody spends the same guess twice. To promote one: find the
    // real scheme (Apple Configurator downloads the IPA to a Mac; unzip it and
    // read CFBundleURLSchemes out of Info.plist), confirm it opens the app,
    // then move the line up with today's date on it.
    //
    // Whole categories are absent for a reason rather than an oversight: nearly
    // every sportsbook, most AI assistants, and most partisan news apps keep
    // their schemes private.
    //
    // Video & streaming
    //   Max                        tried: hbomax://
    //   Paramount+                 tried: paramountplus://
    //
    // Music & audio
    //   Amazon Music               tried: amazonmusic://
    //
    // Messaging
    //   LINE                       tried: line://
    //   KakaoTalk                  tried: kakaotalk://
    //
    // Mail
    //   Fastmail                   tried: fastmail://
    //
    // AI & chat
    //   Gemini                     tried: gemini://
    //   Perplexity                 tried: perplexity://
    //   Copilot                    tried: ms-copilot://
    //   Meta AI                    tried: metaai://
    //   Character.AI               tried: characterai://
    //   Replika                    tried: replika://
    //
    // News & reading
    //   Apple News                 tried: applenews://
    //   Pocket                     tried: pocket://
    //   BBC News                   tried: bbcnews://
    //   Washington Post            tried: washingtonpost://
    //   The Guardian               tried: guardian://
    //   Libby                      tried: libby://
    //   Reuters                    tried: reuters://
    //   AP News                    tried: apnews://
    //   WSJ                        tried: wsj://
    //   Financial Times            tried: ft://
    //   NPR                        tried: npr://
    //   Ground News                tried: groundnews://
    //   Fox News                   tried: foxnews://
    //   Newsmax                    tried: newsmax://
    //   MSNBC                      tried: msnbc://
    //   Politico                   tried: politico://
    //   The Hill                   tried: thehill://
    //
    // Games
    //   Words with Friends         tried: WordsWithFriends3://
    //   Minecraft                  tried: minecraft://
    //   Gardenscapes               tried: gardenscapes://
    //   Genshin Impact             tried: genshinimpact://
    //   Dice Dreams                tried: dicedreams://
    //   Solitaire Grand Harvest    tried: solitairegrandharvest://
    //   8 Ball Pool                tried: eightballpool://
    //   Chess.com                  tried: chesscom://
    //   NYT Games                  tried: nytxwd://
    //   Fortnite                   tried: fortnite://
    //   Call of Duty Mobile        tried: codmobile://
    //   PUBG Mobile                tried: pubgmobile://
    //
    // Shopping
    //   Temu                       tried: temu://
    //   Shein                      tried: shein://
    //   Vinted                     tried: vinted://
    //   Mercari                    tried: mercari://
    //   ASOS                       tried: asos://
    //   H&M                        tried: hm://
    //   Best Buy                   tried: bestbuy://
    //   Wayfair                    tried: wayfair://
    //   Sephora                    tried: sephora://
    //
    // Finance & trading
    //   Binance                    tried: binance://
    //   Crypto.com                 tried: cryptocom://
    //   Webull                     tried: webull://
    //   Monzo                      tried: monzo://
    //
    // Sports
    //   NBA                        tried: nba://
    //   NFL                        tried: nfl://
    //   Bleacher Report            tried: bleacherreport://
    //   Sofascore                  tried: sofascore://
    //
    // Gambling & prediction
    //   DraftKings                 tried: draftkings://
    //   FanDuel                    tried: fanduel://
    //   bet365                     tried: bet365://
    //   Stake                      tried: stake://
    //   BetMGM                     tried: betmgm://
    //   Caesars                    tried: caesars://
    //   ESPN Bet                   tried: espnbet://
    //   Fanatics                   tried: fanatics://
    //   PrizePicks                 tried: prizepicks://
    //   Underdog                   tried: underdog://
    //
    // Dating
    //   Match                      tried: match://
    //   Coffee Meets Bagel         tried: coffeemeetsbagel://
    //   Happn                      tried: happn://
    //   Scruff                     tried: scruff://
    //
    // Food delivery
    //   Grubhub                    tried: grubhub://
    //   Seamless                   tried: seamless://
    //   Wolt                       tried: wolt://
    //
    // Browsing & lurking
    //   Autotrader                 tried: autotrader://

    /// Entry lookup by frozen key — the wire-token half of the 0089 contract.
    static func entry(forKey key: String) -> Entry? {
        known.first { $0.key == key }
    }

    /// The frozen key for a stored scheme, used to backfill and stamp
    /// `Target.catalogKey`. Matches the stored scheme exactly; a target whose
    /// scheme matches no entry (a grandfathered pre-0059 custom app) has no key.
    /// The empty string never matches: Mac bundle-id targets store an empty
    /// scheme, and a future schemeless catalog entry must not stamp its key
    /// onto (or dedupe into) an arbitrary Mac row.
    static func key(forScheme scheme: String) -> String? {
        guard !scheme.isEmpty else { return nil }
        return known.first { $0.scheme == scheme }?.key
    }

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
    /// Display resolution for one symbol name, memoized.
    ///
    /// Whether a name renders depends on the OS the app is *running* on, not
    /// the SDK it was built against, so this has to stay a runtime check — the
    /// floor is iOS 17 and the catalog is authored against a much later SDK.
    /// What changed (2026-08-05) is **when** it runs.
    ///
    /// It used to run for the whole catalog at once, in a lazy static built on
    /// the add screen's first body evaluation — 144 `UIImage(systemName:)`
    /// calls to answer a question about the dozen rows on screen. Laying out
    /// the real screen, that cost a median **322ms on its first presentation
    /// against 191ms** once resolution moved here; presenting it again is
    /// unchanged either way. That is the shape the screen was reported with:
    /// slow the first time, fine afterwards.
    ///
    /// Beware measuring this in isolation. Both micro-benchmarks that looked
    /// conclusive were artefacts — the first `UIImage(systemName:)` in a
    /// process pays a warm-up that swamps the rest, and XCTest runs a class's
    /// tests alphabetically, so an earlier test had already resolved every
    /// name. Only the A/B on the whole screen survived scrutiny; see
    /// `AddScreenRenderTests`.
    ///
    /// Caching is correct rather than merely faster because the answer cannot
    /// change while the process runs.
    @MainActor
    static func displaySymbol(_ name: String, fallback: String) -> String {
        if let hit = displayCache[name] { return hit }
        #if canImport(UIKit)
        let resolved = UIImage(systemName: name) == nil ? fallback : name
        #else
        let resolved = name
        #endif
        displayCache[name] = resolved
        return resolved
    }

    @MainActor private static var displayCache: [String: String] = [:]

    /// How many distinct names `displaySymbol` has resolved so far.
    ///
    /// This exists for `AddScreenRenderTests`, which asks the question the
    /// move above was made to answer — does opening the add screen resolve the
    /// dozen rows on screen, or the whole catalog? — as a **count**
    /// rather than a stopwatch. The count is the same number on a laptop and
    /// on a contended CI runner; the stopwatch was not, which is what made the
    /// timing version of that guard a flake (see the test).
    @MainActor static var resolvedSymbolCount: Int { displayCache.count }

    /// Normalize a scheme like "myapp" → "myapp://".
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "\(trimmed)://"
    }
}
