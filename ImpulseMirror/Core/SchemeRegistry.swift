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
/// 0065 gave that ceiling a pressure valve. A user who cannot find their app can
/// request it, and those requests are the input to growing this list: the count
/// per name decides which of `wishlist`'s scheme hunts is worth an afternoon.
/// The ceiling is unchanged — a request does not track anything — but it is no
/// longer silent, which is what 0059 accepted and said it would revisit.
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
        var id: String { scheme.isEmpty ? name : scheme }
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
        /// Other names people call this app, matched by search and by the app
        /// request sheet (0065).
        ///
        /// Without these, searching "Twitter" returns **nothing** — the entry
        /// is named X, and `AppSearch` only ever saw the display name. Every
        /// rename has that shape (Max was HBO Max, Threads answers to
        /// `barcelona://`), as does every nickname somebody types before the
        /// full name. Aliases are display and search only: `AppCode` keys off
        /// the entry, so the corpus vocabulary is untouched by anything here.
        ///
        /// `var` with a default so the memberwise initialiser keeps the 145
        /// existing call sites valid — a `let` with a default is excluded from
        /// it entirely.
        var aliases: [String] = []
    }

    /// Well-known custom URL schemes for common apps (0001, expanded 0061).
    /// These aren't published by Apple and can drift between app versions —
    /// `openURL` reports the failure, which becomes a `target.open_failed`
    /// ledger row rather than a silently dead button.
    /// An app not listed here cannot be tracked at all since 0059.
    static let known: [Entry] = [
        // Social & feed
        Entry(name: "Instagram", scheme: "instagram://", verifiedOn: "2026-08-05", symbol: "camera", category: .social, aliases: ["Insta", "IG"]),
        Entry(name: "TikTok", scheme: "tiktok://", verifiedOn: "2026-08-05", symbol: "music.note", category: .social),
        Entry(name: "X", scheme: "twitter://", verifiedOn: "2026-08-05", symbol: "bird", category: .social, aliases: ["Twitter"]),
        Entry(name: "Reddit", scheme: "reddit://", verifiedOn: "2026-08-05", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Facebook", scheme: "fb://", verifiedOn: "2026-08-05", symbol: "person.2", category: .social, aliases: ["FB", "Meta"]),
        Entry(name: "Threads", scheme: "barcelona://", verifiedOn: "2026-08-05", symbol: "at", category: .social),
        Entry(name: "Snapchat", scheme: "snapchat://", verifiedOn: "2026-08-05", symbol: "camera.fill", category: .social, aliases: ["Snap"]),
        Entry(name: "Pinterest", scheme: "pinterest://", verifiedOn: "2026-08-05", symbol: "pin.fill", category: .social),
        Entry(name: "LinkedIn", scheme: "linkedin://", verifiedOn: "2026-08-05", symbol: "briefcase.fill", category: .social, aliases: ["Linked In"]),
        Entry(name: "Tumblr", scheme: "tumblr://", verifiedOn: "2026-08-05", symbol: "text.bubble.fill", category: .social),
        Entry(name: "BeReal", scheme: "bereal://", verifiedOn: "2026-08-05", symbol: "circle.circle", category: .social),
        Entry(name: "Nextdoor", scheme: "nextdoor://", verifiedOn: "2026-08-05", symbol: "mappin.and.ellipse", category: .social),
        Entry(name: "Quora", scheme: "quora://", verifiedOn: "2026-08-05", symbol: "questionmark.bubble", category: .social),
        Entry(name: "RedNote", scheme: "xhsdiscover://", verifiedOn: "2026-08-05", symbol: "book.closed", category: .social),
        Entry(name: "Bluesky", scheme: "bluesky://", verifiedOn: "2026-08-05", symbol: "cloud", category: .social),
        Entry(name: "Mastodon", scheme: "mastodon://", verifiedOn: "2026-08-05", symbol: "network", category: .social),
        // Video & streaming
        Entry(name: "YouTube", scheme: "youtube://", verifiedOn: "2026-08-05", symbol: "play.rectangle", category: .video, aliases: ["YT"]),
        Entry(name: "Netflix", scheme: "nflx://", verifiedOn: "2026-08-05", symbol: "film.fill", category: .video),
        Entry(name: "Twitch", scheme: "twitch://", verifiedOn: "2026-08-05", symbol: "gamecontroller.fill", category: .video, aliases: ["Twitch TV"]),
        Entry(name: "Disney+", scheme: "disneyplus://", verifiedOn: "2026-08-05", symbol: "sparkles.tv", category: .video, aliases: ["Disney Plus", "Disney"]),
        Entry(name: "Hulu", scheme: "hulu://", verifiedOn: "2026-08-05", symbol: "tv", category: .video),
        Entry(name: "Vimeo", scheme: "vimeo://", verifiedOn: "2026-08-05", symbol: "video", category: .video),
        Entry(name: "Apple TV", scheme: "videos://", verifiedOn: "2026-08-05", symbol: "appletv", category: .video),
        Entry(name: "Prime Video", scheme: "aiv://", verifiedOn: "2026-08-05", symbol: "play.tv", category: .video, aliases: ["Amazon Prime", "Amazon Prime Video"]),
        Entry(name: "Crunchyroll", scheme: "crunchyroll://", verifiedOn: "2026-08-05", symbol: "popcorn", category: .video),
        Entry(name: "Plex", scheme: "plex://", verifiedOn: "2026-08-05", symbol: "server.rack", category: .video),
        Entry(name: "Peacock", scheme: "peacock://", verifiedOn: "2026-08-05", symbol: "play.circle", category: .video),
        Entry(name: "Kick", scheme: "kick://", verifiedOn: "2026-08-05", symbol: "dot.radiowaves.left.and.right", category: .video),
        Entry(name: "Tubi", scheme: "tubitv://", verifiedOn: "2026-08-05", symbol: "play.rectangle.on.rectangle", category: .video),
        // Music & audio
        Entry(name: "Spotify", scheme: "spotify://", verifiedOn: "2026-08-05", symbol: "headphones", category: .music),
        Entry(name: "Apple Music", scheme: "music://", verifiedOn: "2026-08-05", symbol: "music.note.list", category: .music),
        Entry(name: "SoundCloud", scheme: "soundcloud://", verifiedOn: "2026-08-05", symbol: "waveform", category: .music),
        Entry(name: "Audible", scheme: "audible://", verifiedOn: "2026-08-05", symbol: "headphones.circle", category: .music),
        Entry(name: "Overcast", scheme: "overcast://", verifiedOn: "2026-08-05", symbol: "mic.circle", category: .music),
        Entry(name: "Tidal", scheme: "tidal://", verifiedOn: "2026-08-05", symbol: "water.waves", category: .music),
        Entry(name: "Pandora", scheme: "pandora://", verifiedOn: "2026-08-05", symbol: "radio", category: .music),
        Entry(name: "YouTube Music", scheme: "youtubemusic://", verifiedOn: "2026-08-05", symbol: "music.note.tv", category: .music),
        Entry(name: "Pocket Casts", scheme: "pktc://", verifiedOn: "2026-08-05", symbol: "antenna.radiowaves.left.and.right", category: .music),
        // Messaging
        Entry(name: "WhatsApp", scheme: "whatsapp://", verifiedOn: "2026-08-05", symbol: "phone.bubble", category: .messaging, aliases: ["Whats App", "WA"]),
        Entry(name: "Messenger", scheme: "fb-messenger://", verifiedOn: "2026-08-05", symbol: "ellipsis.message.fill", category: .messaging, aliases: ["Facebook Messenger", "FB Messenger"]),
        Entry(name: "Telegram", scheme: "tg://", verifiedOn: "2026-08-05", symbol: "paperplane.fill", category: .messaging),
        Entry(name: "Discord", scheme: "discord://", verifiedOn: "2026-08-05", symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(name: "Slack", scheme: "slack://", verifiedOn: "2026-08-05", symbol: "number", category: .messaging),
        Entry(name: "iMessage", scheme: "sms://", verifiedOn: "2026-08-05", symbol: "message.fill", category: .messaging),
        Entry(name: "Signal", scheme: "sgnl://", verifiedOn: "2026-08-05", symbol: "lock.shield", category: .messaging),
        Entry(name: "Viber", scheme: "viber://", verifiedOn: "2026-08-05", symbol: "phone.circle", category: .messaging),
        Entry(name: "Teams", scheme: "msteams://", verifiedOn: "2026-08-05", symbol: "person.3", category: .messaging),
        Entry(name: "WeChat", scheme: "weixin://", verifiedOn: "2026-08-05", symbol: "message.circle", category: .messaging),
        Entry(name: "GroupMe", scheme: "groupme://", verifiedOn: "2026-08-05", symbol: "person.2.circle", category: .messaging),
        // Mail
        Entry(name: "Gmail", scheme: "googlegmail://", verifiedOn: "2026-08-05", symbol: "envelope", category: .mail),
        Entry(name: "Outlook", scheme: "ms-outlook://", verifiedOn: "2026-08-05", symbol: "envelope.badge", category: .mail),
        Entry(name: "Spark", scheme: "readdle-spark://", verifiedOn: "2026-08-05", symbol: "tray.2", category: .mail),
        Entry(name: "Proton Mail", scheme: "protonmail://", verifiedOn: "2026-08-05", symbol: "envelope.circle.fill", category: .mail),
        Entry(name: "Yahoo Mail", scheme: "ymail://", verifiedOn: "2026-08-05", symbol: "envelope.open.fill", category: .mail),
        Entry(name: "Apple Mail", scheme: "message://", verifiedOn: "2026-08-05", symbol: "envelope.fill", category: .mail),
        Entry(name: "Superhuman", scheme: "superhuman://", verifiedOn: "2026-08-05", symbol: "hare", category: .mail),
        Entry(name: "HEY", scheme: "hey://", verifiedOn: "2026-08-05", symbol: "tray.full", category: .mail),
        // AI & chat
        Entry(name: "ChatGPT", scheme: "chatgpt://", verifiedOn: "2026-08-05", symbol: "sparkles", category: .ai),
        Entry(name: "Claude", scheme: "claude://", verifiedOn: "2026-08-05", symbol: "sparkle", category: .ai),
        Entry(name: "DeepSeek", scheme: "deepseek://", verifiedOn: "2026-08-05", symbol: "magnifyingglass.circle", category: .ai),
        // Universal link, not a scheme: the IPA (ai.x.GrokApp) declares no
        // CFBundleURLSchemes, only an associated domain. The reflection view
        // opens https entries with `.universalLinksOnly`, so a missing app
        // fails into the same "we couldn't open" path as a dead scheme.
        Entry(name: "Grok", scheme: "https://grok.com", verifiedOn: "2026-08-06", symbol: "atom", category: .ai),
        // News & reading
        Entry(name: "Substack", scheme: "substack://", verifiedOn: "2026-08-05", symbol: "envelope.open", category: .news),
        Entry(name: "Medium", scheme: "medium://", verifiedOn: "2026-08-05", symbol: "text.justify.left", category: .news),
        Entry(name: "Apple Books", scheme: "ibooks://", verifiedOn: "2026-08-05", symbol: "book.fill", category: .news),
        Entry(name: "NYT", scheme: "nytimes://", verifiedOn: "2026-08-05", symbol: "newspaper.fill", category: .news),
        Entry(name: "Flipboard", scheme: "flipboard://", verifiedOn: "2026-08-05", symbol: "square.stack", category: .news),
        Entry(name: "Feedly", scheme: "feedly://", verifiedOn: "2026-08-05", symbol: "list.bullet.rectangle", category: .news),
        Entry(name: "Kindle", scheme: "kindle://", verifiedOn: "2026-08-05", symbol: "book", category: .news),
        Entry(name: "Wikipedia", scheme: "wikipedia://", verifiedOn: "2026-08-05", symbol: "character.book.closed", category: .news),
        Entry(name: "Google News", scheme: "googlenews://", verifiedOn: "2026-08-05", symbol: "doc.richtext", category: .news),
        Entry(name: "CNN", scheme: "cnn://", verifiedOn: "2026-08-05", symbol: "bolt.horizontal.circle", category: .news),
        Entry(name: "Bloomberg", scheme: "bloomberg://", verifiedOn: "2026-08-05", symbol: "chart.bar.xaxis", category: .news),
        Entry(name: "Al Jazeera", scheme: "aljazeera://", verifiedOn: "2026-08-05", symbol: "globe.central.south.asia", category: .news),
        Entry(name: "Sky News", scheme: "skynews://", verifiedOn: "2026-08-05", symbol: "cloud.sun", category: .news),
        Entry(name: "SmartNews", scheme: "smartnews://", verifiedOn: "2026-08-05", symbol: "rectangle.3.group", category: .news),
        Entry(name: "News Break", scheme: "newsbreak://", verifiedOn: "2026-08-05", symbol: "dot.radiowaves.up.forward", category: .news),
        // Games
        Entry(name: "Clash of Clans", scheme: "clashofclans://", verifiedOn: "2026-08-05", symbol: "shield.fill", category: .games),
        Entry(name: "Roblox", scheme: "roblox://", verifiedOn: "2026-08-05", symbol: "cube.fill", category: .games),
        Entry(name: "Candy Crush Saga", scheme: "candycrushsaga://", verifiedOn: "2026-08-05", symbol: "square.grid.3x3.fill", category: .games),
        Entry(name: "Royal Match", scheme: "royalmatch://", verifiedOn: "2026-08-05", symbol: "crown.fill", category: .games),
        Entry(name: "Monopoly Go", scheme: "monopolygo://", verifiedOn: "2026-08-05", symbol: "dollarsign.square", category: .games),
        Entry(name: "Coin Master", scheme: "coinmaster://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle.fill", category: .games),
        Entry(name: "Homescapes", scheme: "homescapes://", verifiedOn: "2026-08-05", symbol: "house.fill", category: .games),
        Entry(name: "Toon Blast", scheme: "toonblast://", verifiedOn: "2026-08-05", symbol: "burst.fill", category: .games),
        Entry(name: "Township", scheme: "township://", verifiedOn: "2026-08-05", symbol: "building.2.fill", category: .games),
        Entry(name: "Hay Day", scheme: "hayday://", verifiedOn: "2026-08-05", symbol: "carrot", category: .games),
        Entry(name: "Clash Royale", scheme: "clashroyale://", verifiedOn: "2026-08-05", symbol: "shield.lefthalf.filled", category: .games),
        Entry(name: "Brawl Stars", scheme: "brawlstars://", verifiedOn: "2026-08-05", symbol: "star.fill", category: .games),
        Entry(name: "Pokémon GO", scheme: "pokemongo://", verifiedOn: "2026-08-05", symbol: "location.circle.fill", category: .games),
        Entry(name: "Honkai Star Rail", scheme: "honkaistarrail://", verifiedOn: "2026-08-05", symbol: "moon.stars.fill", category: .games),
        Entry(name: "Marvel Snap", scheme: "marvelsnap://", verifiedOn: "2026-08-05", symbol: "bolt.fill", category: .games),
        Entry(name: "Bingo Blitz", scheme: "bingoblitz://", verifiedOn: "2026-08-05", symbol: "circle.grid.3x3.fill", category: .games),
        Entry(name: "Subway Surfers", scheme: "subwaysurfers://", verifiedOn: "2026-08-05", symbol: "figure.run", category: .games),
        Entry(name: "Free Fire", scheme: "freefire://", verifiedOn: "2026-08-05", symbol: "bolt.circle.fill", category: .games),
        Entry(name: "Among Us", scheme: "amongus://", verifiedOn: "2026-08-05", symbol: "person.fill.questionmark", category: .games),
        // Shopping
        Entry(name: "Amazon", scheme: "com.amazon.mobile.shopping://", verifiedOn: "2026-08-05", symbol: "cart", category: .shopping, aliases: ["Amazon Shopping"]),
        Entry(name: "eBay", scheme: "ebay://", verifiedOn: "2026-08-05", symbol: "tag", category: .shopping),
        Entry(name: "Walmart", scheme: "walmart://", verifiedOn: "2026-08-05", symbol: "cart.fill", category: .shopping),
        Entry(name: "Etsy", scheme: "etsy://", verifiedOn: "2026-08-05", symbol: "scissors", category: .shopping),
        Entry(name: "Target", scheme: "target://", verifiedOn: "2026-08-05", symbol: "target", category: .shopping),
        Entry(name: "AliExpress", scheme: "aliexpress://", verifiedOn: "2026-08-05", symbol: "shippingbox.fill", category: .shopping),
        Entry(name: "Poshmark", scheme: "poshmark://", verifiedOn: "2026-08-05", symbol: "tshirt", category: .shopping),
        Entry(name: "Depop", scheme: "depop://", verifiedOn: "2026-08-05", symbol: "tshirt.fill", category: .shopping),
        Entry(name: "StockX", scheme: "stockx://", verifiedOn: "2026-08-05", symbol: "bag.circle", category: .shopping),
        Entry(name: "Zara", scheme: "zara://", verifiedOn: "2026-08-05", symbol: "bag.circle.fill", category: .shopping),
        Entry(name: "Costco", scheme: "costco://", verifiedOn: "2026-08-05", symbol: "cart.circle", category: .shopping),
        // Finance & trading
        Entry(name: "Venmo", scheme: "venmo://", verifiedOn: "2026-08-05", symbol: "arrow.left.arrow.right.circle", category: .finance),
        Entry(name: "PayPal", scheme: "paypal://", verifiedOn: "2026-08-05", symbol: "creditcard", category: .finance),
        Entry(name: "Cash App", scheme: "squarecash://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle", category: .finance),
        Entry(name: "Coinbase", scheme: "com.coinbase.consumer://", verifiedOn: "2026-08-05", symbol: "bitcoinsign.circle", category: .finance),
        Entry(name: "Robinhood", scheme: "robinhood://", verifiedOn: "2026-08-05", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Revolut", scheme: "revolut://", verifiedOn: "2026-08-05", symbol: "creditcard.circle", category: .finance),
        Entry(name: "E*TRADE", scheme: "etrade://", verifiedOn: "2026-08-05", symbol: "chart.xyaxis.line", category: .finance),
        Entry(name: "Fidelity", scheme: "fidelity://", verifiedOn: "2026-08-05", symbol: "building.columns.fill", category: .finance),
        // Sports
        Entry(name: "ESPN", scheme: "sportscenter://", verifiedOn: "2026-08-05", symbol: "sportscourt", category: .sports),
        Entry(name: "The Athletic", scheme: "theathletic://", verifiedOn: "2026-08-05", symbol: "newspaper.circle", category: .sports),
        Entry(name: "FotMob", scheme: "fotmob://", verifiedOn: "2026-08-05", symbol: "soccerball", category: .sports),
        Entry(name: "theScore", scheme: "thescore://", verifiedOn: "2026-08-05", symbol: "list.star", category: .sports),
        // Gambling & prediction
        Entry(name: "Sleeper", scheme: "sleeper://", verifiedOn: "2026-08-05", symbol: "moon.zzz", category: .gambling),
        Entry(name: "Polymarket", scheme: "polymarket://", verifiedOn: "2026-08-05", symbol: "chart.pie", category: .gambling),
        Entry(name: "Kalshi", scheme: "kalshi://", verifiedOn: "2026-08-05", symbol: "percent", category: .gambling),
        // Dating
        Entry(name: "Tinder", scheme: "tinder://", verifiedOn: "2026-08-05", symbol: "flame", category: .dating),
        Entry(name: "Hinge", scheme: "hinge://", verifiedOn: "2026-08-05", symbol: "heart", category: .dating),
        Entry(name: "Bumble", scheme: "bumble://", verifiedOn: "2026-08-05", symbol: "heart.circle", category: .dating),
        Entry(name: "Grindr", scheme: "grindr://", verifiedOn: "2026-08-05", symbol: "mappin.circle", category: .dating),
        Entry(name: "OkCupid", scheme: "okcupid://", verifiedOn: "2026-08-05", symbol: "checkmark.circle", category: .dating),
        Entry(name: "Feeld", scheme: "feeld://", verifiedOn: "2026-08-05", symbol: "heart.text.square", category: .dating),
        Entry(name: "Raya", scheme: "raya://", verifiedOn: "2026-08-05", symbol: "star.circle", category: .dating),
        // Habit & streak
        Entry(name: "Duolingo", scheme: "duolingo://", verifiedOn: "2026-08-05", symbol: "flame.fill", category: .habit),
        Entry(name: "Strava", scheme: "strava://", verifiedOn: "2026-08-05", symbol: "figure.run.circle", category: .habit),
        Entry(name: "MyFitnessPal", scheme: "mfp://", verifiedOn: "2026-08-05", symbol: "fork.knife.circle", category: .habit),
        Entry(name: "Apple Fitness", scheme: "fitnessapp://", verifiedOn: "2026-08-05", symbol: "heart.circle.fill", category: .habit),
        Entry(name: "Finch", scheme: "finch://", verifiedOn: "2026-08-05", symbol: "bird.fill", category: .habit),
        // Food delivery
        Entry(name: "DoorDash", scheme: "doordash://", verifiedOn: "2026-08-05", symbol: "takeoutbag.and.cup.and.straw", category: .delivery),
        Entry(name: "Uber Eats", scheme: "ubereats://", verifiedOn: "2026-08-05", symbol: "fork.knife", category: .delivery),
        Entry(name: "Deliveroo", scheme: "deliveroo://", verifiedOn: "2026-08-05", symbol: "bicycle", category: .delivery),
        Entry(name: "Instacart", scheme: "instacart://", verifiedOn: "2026-08-05", symbol: "cart.badge.plus", category: .delivery),
        Entry(name: "Just Eat", scheme: "justeat://", verifiedOn: "2026-08-05", symbol: "fork.knife.circle.fill", category: .delivery),
        Entry(name: "Postmates", scheme: "postmates://", verifiedOn: "2026-08-05", symbol: "shippingbox.circle", category: .delivery),
        Entry(name: "Zomato", scheme: "zomato://", verifiedOn: "2026-08-05", symbol: "cup.and.saucer.fill", category: .delivery),
        Entry(name: "Swiggy", scheme: "swiggy://", verifiedOn: "2026-08-05", symbol: "scooter", category: .delivery),
        Entry(name: "Starbucks", scheme: "starbucks://", verifiedOn: "2026-08-05", symbol: "mug.fill", category: .delivery),
        // Browsing & lurking
        Entry(name: "Zillow", scheme: "zillow://", verifiedOn: "2026-08-05", symbol: "house.circle", category: .browsing),
        Entry(name: "Redfin", scheme: "redfin://", verifiedOn: "2026-08-05", symbol: "building.2.crop.circle", category: .browsing),
        Entry(name: "Rightmove", scheme: "rightmove://", verifiedOn: "2026-08-05", symbol: "key", category: .browsing),
    ]

    // MARK: - Wanted, once someone finds a scheme

    /// An app worth mirroring whose URL scheme nobody has confirmed yet (0061,
    /// promoted from a comment to data by 0065).
    ///
    /// **Never rendered as a catalog row.** 0061's rule holds: a catalog entry
    /// is a promise that tapping "Open" opens something, and an entry with no
    /// scheme quietly is not. This list exists so that when a user *requests*
    /// an app we can answer specifically — "on our wishlist too, no working
    /// link yet" — instead of thanking them blankly for something we already
    /// know about. It is consulted at request time and nowhere else.
    ///
    /// `tried` is the candidate that was TRIED AND FAILED, recorded so nobody
    /// spends the same guess twice. To promote one: find the real scheme (Apple
    /// Configurator downloads the IPA to a Mac; unzip it and read
    /// CFBundleURLSchemes out of Info.plist), confirm it opens the app, then
    /// move the line into `known` with today's date on it.
    ///
    /// Whole categories are absent for a reason rather than an oversight:
    /// nearly every sportsbook, most AI assistants, and most partisan news apps
    /// keep their schemes private.
    ///
    /// `scripts/check-schemes.py` parses this array. Changing its shape means
    /// changing `WANTED_RE` in the same commit — the script exits rather than
    /// silently reporting an empty wishlist.
    struct Wish: Identifiable, Hashable {
        var id: String { name }
        let name: String
        /// The candidate scheme that did not work.
        let tried: String
        let category: Category
        /// Other names people call this app. Same purpose as `Entry.aliases`:
        /// a request for "HBO Max" should match the wishlist's "Max".
        var aliases: [String] = []
    }

    static let wishlist: [Wish] = [
        // Video & streaming
        Wish(name: "Max", tried: "hbomax://", category: .video, aliases: ["HBO Max", "HBO"]),
        Wish(name: "Paramount+", tried: "paramountplus://", category: .video),
        // Music & audio
        Wish(name: "Amazon Music", tried: "amazonmusic://", category: .music),
        // Messaging
        Wish(name: "LINE", tried: "line://", category: .messaging),
        Wish(name: "KakaoTalk", tried: "kakaotalk://", category: .messaging),
        // Mail
        Wish(name: "Fastmail", tried: "fastmail://", category: .mail),
        // AI & chat
        Wish(name: "Gemini", tried: "gemini://", category: .ai),
        Wish(name: "Perplexity", tried: "perplexity://", category: .ai),
        Wish(name: "Copilot", tried: "ms-copilot://", category: .ai),
        Wish(name: "Meta AI", tried: "metaai://", category: .ai),
        Wish(name: "Character.AI", tried: "characterai://", category: .ai),
        Wish(name: "Replika", tried: "replika://", category: .ai),
        // News & reading
        Wish(name: "Apple News", tried: "applenews://", category: .news, aliases: ["News"]),
        Wish(name: "Pocket", tried: "pocket://", category: .news),
        Wish(name: "BBC News", tried: "bbcnews://", category: .news),
        Wish(name: "Washington Post", tried: "washingtonpost://", category: .news),
        Wish(name: "The Guardian", tried: "guardian://", category: .news),
        Wish(name: "Libby", tried: "libby://", category: .news),
        Wish(name: "Reuters", tried: "reuters://", category: .news),
        Wish(name: "AP News", tried: "apnews://", category: .news),
        Wish(name: "WSJ", tried: "wsj://", category: .news),
        Wish(name: "Financial Times", tried: "ft://", category: .news),
        Wish(name: "NPR", tried: "npr://", category: .news),
        Wish(name: "Ground News", tried: "groundnews://", category: .news),
        Wish(name: "Fox News", tried: "foxnews://", category: .news),
        Wish(name: "Newsmax", tried: "newsmax://", category: .news),
        Wish(name: "MSNBC", tried: "msnbc://", category: .news),
        Wish(name: "Politico", tried: "politico://", category: .news),
        Wish(name: "The Hill", tried: "thehill://", category: .news),
        // Games
        Wish(name: "Words with Friends", tried: "WordsWithFriends3://", category: .games),
        Wish(name: "Minecraft", tried: "minecraft://", category: .games),
        Wish(name: "Gardenscapes", tried: "gardenscapes://", category: .games),
        Wish(name: "Genshin Impact", tried: "genshinimpact://", category: .games),
        Wish(name: "Dice Dreams", tried: "dicedreams://", category: .games),
        Wish(name: "Solitaire Grand Harvest", tried: "solitairegrandharvest://", category: .games),
        Wish(name: "8 Ball Pool", tried: "eightballpool://", category: .games),
        Wish(name: "Chess.com", tried: "chesscom://", category: .games),
        Wish(name: "NYT Games", tried: "nytxwd://", category: .games, aliases: ["Wordle", "Connections", "New York Times Games"]),
        Wish(name: "Fortnite", tried: "fortnite://", category: .games),
        Wish(name: "Call of Duty Mobile", tried: "codmobile://", category: .games),
        Wish(name: "PUBG Mobile", tried: "pubgmobile://", category: .games),
        // Shopping
        Wish(name: "Temu", tried: "temu://", category: .shopping),
        Wish(name: "Shein", tried: "shein://", category: .shopping),
        Wish(name: "Vinted", tried: "vinted://", category: .shopping),
        Wish(name: "Mercari", tried: "mercari://", category: .shopping),
        Wish(name: "ASOS", tried: "asos://", category: .shopping),
        Wish(name: "H&M", tried: "hm://", category: .shopping),
        Wish(name: "Best Buy", tried: "bestbuy://", category: .shopping),
        Wish(name: "Wayfair", tried: "wayfair://", category: .shopping),
        Wish(name: "Sephora", tried: "sephora://", category: .shopping),
        // Finance & trading
        Wish(name: "Binance", tried: "binance://", category: .finance),
        Wish(name: "Crypto.com", tried: "cryptocom://", category: .finance),
        Wish(name: "Webull", tried: "webull://", category: .finance),
        Wish(name: "Monzo", tried: "monzo://", category: .finance),
        // Sports
        Wish(name: "NBA", tried: "nba://", category: .sports),
        Wish(name: "NFL", tried: "nfl://", category: .sports),
        Wish(name: "Bleacher Report", tried: "bleacherreport://", category: .sports),
        Wish(name: "Sofascore", tried: "sofascore://", category: .sports),
        // Gambling & prediction
        Wish(name: "DraftKings", tried: "draftkings://", category: .gambling),
        Wish(name: "FanDuel", tried: "fanduel://", category: .gambling),
        Wish(name: "bet365", tried: "bet365://", category: .gambling),
        Wish(name: "Stake", tried: "stake://", category: .gambling),
        Wish(name: "BetMGM", tried: "betmgm://", category: .gambling),
        Wish(name: "Caesars", tried: "caesars://", category: .gambling),
        Wish(name: "ESPN Bet", tried: "espnbet://", category: .gambling),
        Wish(name: "Fanatics", tried: "fanatics://", category: .gambling),
        Wish(name: "PrizePicks", tried: "prizepicks://", category: .gambling),
        Wish(name: "Underdog", tried: "underdog://", category: .gambling),
        // Dating
        Wish(name: "Match", tried: "match://", category: .dating),
        Wish(name: "Coffee Meets Bagel", tried: "coffeemeetsbagel://", category: .dating),
        Wish(name: "Happn", tried: "happn://", category: .dating),
        Wish(name: "Scruff", tried: "scruff://", category: .dating),
        // Food delivery
        Wish(name: "Grubhub", tried: "grubhub://", category: .delivery),
        Wish(name: "Seamless", tried: "seamless://", category: .delivery),
        Wish(name: "Wolt", tried: "wolt://", category: .delivery),
        // Browsing & lurking
        Wish(name: "Autotrader", tried: "autotrader://", category: .browsing),
    ]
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
