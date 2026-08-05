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
        /// The custom scheme, or empty. Empty is a normal state, not a gap: an
        /// app whose scheme has not been confirmed still tracks, charts, and
        /// appears in the weekly review — only the "Open" shortcut is missing.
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
        Entry(name: "Instagram", scheme: "instagram://", verifiedOn: "2026-08-05", symbol: "camera", category: .social),
        Entry(name: "TikTok", scheme: "tiktok://", verifiedOn: "2026-08-05", symbol: "music.note", category: .social),
        Entry(name: "X", scheme: "twitter://", verifiedOn: "2026-08-05", symbol: "bird", category: .social),
        Entry(name: "Reddit", scheme: "reddit://", verifiedOn: "2026-08-05", symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Facebook", scheme: "fb://", verifiedOn: "2026-08-05", symbol: "person.2", category: .social),
        Entry(name: "Threads", scheme: "barcelona://", verifiedOn: "2026-08-05", symbol: "at", category: .social),
        Entry(name: "Snapchat", scheme: "snapchat://", verifiedOn: "2026-08-05", symbol: "camera.fill", category: .social),
        Entry(name: "Pinterest", scheme: "pinterest://", verifiedOn: "2026-08-05", symbol: "pin.fill", category: .social),
        Entry(name: "LinkedIn", scheme: "linkedin://", verifiedOn: "2026-08-05", symbol: "briefcase.fill", category: .social),
        Entry(name: "Tumblr", scheme: "tumblr://", verifiedOn: "2026-08-05", symbol: "text.bubble.fill", category: .social),
        Entry(name: "BeReal", scheme: "bereal://", verifiedOn: "2026-08-05", symbol: "circle.circle", category: .social),
        Entry(name: "Nextdoor", scheme: "nextdoor://", verifiedOn: "2026-08-05", symbol: "mappin.and.ellipse", category: .social),
        Entry(name: "Quora", scheme: "quora://", verifiedOn: "2026-08-05", symbol: "questionmark.bubble", category: .social),
        Entry(name: "RedNote", scheme: "xhsdiscover://", verifiedOn: "2026-08-05", symbol: "book.closed", category: .social),
        Entry(name: "Bluesky", scheme: "bluesky://", verifiedOn: "2026-08-05", symbol: "cloud", category: .social),
        Entry(name: "Mastodon", scheme: "mastodon://", verifiedOn: "2026-08-05", symbol: "network", category: .social),
        // Video & streaming
        Entry(name: "YouTube", scheme: "youtube://", verifiedOn: "2026-08-05", symbol: "play.rectangle", category: .video),
        Entry(name: "Netflix", scheme: "nflx://", verifiedOn: "2026-08-05", symbol: "film.fill", category: .video),
        Entry(name: "Twitch", scheme: "twitch://", verifiedOn: "2026-08-05", symbol: "gamecontroller.fill", category: .video),
        Entry(name: "Disney+", scheme: "disneyplus://", verifiedOn: "2026-08-05", symbol: "sparkles.tv", category: .video),
        Entry(name: "Hulu", scheme: "hulu://", verifiedOn: "2026-08-05", symbol: "tv", category: .video),
        Entry(name: "Vimeo", scheme: "vimeo://", verifiedOn: "2026-08-05", symbol: "video", category: .video),
        Entry(name: "Apple TV", scheme: "videos://", verifiedOn: "2026-08-05", symbol: "appletv", category: .video),
        Entry(name: "Prime Video", scheme: "aiv://", verifiedOn: "2026-08-05", symbol: "play.tv", category: .video),
        Entry(name: "Max", scheme: "", verifiedOn: "", symbol: "rectangle.stack.badge.play", category: .video),
        Entry(name: "Crunchyroll", scheme: "crunchyroll://", verifiedOn: "2026-08-05", symbol: "popcorn", category: .video),
        Entry(name: "Plex", scheme: "plex://", verifiedOn: "2026-08-05", symbol: "server.rack", category: .video),
        Entry(name: "Peacock", scheme: "peacock://", verifiedOn: "2026-08-05", symbol: "play.circle", category: .video),
        Entry(name: "Paramount+", scheme: "", verifiedOn: "", symbol: "mountain.2", category: .video),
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
        Entry(name: "Amazon Music", scheme: "", verifiedOn: "", symbol: "music.quarternote.3", category: .music),
        // Messaging
        Entry(name: "WhatsApp", scheme: "whatsapp://", verifiedOn: "2026-08-05", symbol: "phone.bubble", category: .messaging),
        Entry(name: "Messenger", scheme: "fb-messenger://", verifiedOn: "2026-08-05", symbol: "ellipsis.message.fill", category: .messaging),
        Entry(name: "Telegram", scheme: "tg://", verifiedOn: "2026-08-05", symbol: "paperplane.fill", category: .messaging),
        Entry(name: "Discord", scheme: "discord://", verifiedOn: "2026-08-05", symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(name: "Slack", scheme: "slack://", verifiedOn: "2026-08-05", symbol: "number", category: .messaging),
        Entry(name: "iMessage", scheme: "sms://", verifiedOn: "2026-08-05", symbol: "message.fill", category: .messaging),
        Entry(name: "Signal", scheme: "sgnl://", verifiedOn: "2026-08-05", symbol: "lock.shield", category: .messaging),
        Entry(name: "Viber", scheme: "viber://", verifiedOn: "2026-08-05", symbol: "phone.circle", category: .messaging),
        Entry(name: "Teams", scheme: "msteams://", verifiedOn: "2026-08-05", symbol: "person.3", category: .messaging),
        Entry(name: "WeChat", scheme: "weixin://", verifiedOn: "2026-08-05", symbol: "message.circle", category: .messaging),
        Entry(name: "LINE", scheme: "", verifiedOn: "", symbol: "text.bubble", category: .messaging),
        Entry(name: "KakaoTalk", scheme: "", verifiedOn: "", symbol: "bubble.right", category: .messaging),
        Entry(name: "GroupMe", scheme: "groupme://", verifiedOn: "2026-08-05", symbol: "person.2.circle", category: .messaging),
        // Mail
        Entry(name: "Gmail", scheme: "googlegmail://", verifiedOn: "2026-08-05", symbol: "envelope", category: .mail),
        Entry(name: "Outlook", scheme: "ms-outlook://", verifiedOn: "2026-08-05", symbol: "envelope.badge", category: .mail),
        Entry(name: "Spark", scheme: "readdle-spark://", verifiedOn: "2026-08-05", symbol: "tray.2", category: .mail),
        Entry(name: "Proton Mail", scheme: "protonmail://", verifiedOn: "2026-08-05", symbol: "envelope.circle.fill", category: .mail),
        Entry(name: "Yahoo Mail", scheme: "ymail://", verifiedOn: "2026-08-05", symbol: "envelope.open.fill", category: .mail),
        Entry(name: "Fastmail", scheme: "", verifiedOn: "", symbol: "tray.and.arrow.down", category: .mail),
        Entry(name: "Apple Mail", scheme: "message://", verifiedOn: "2026-08-05", symbol: "envelope.fill", category: .mail),
        Entry(name: "Superhuman", scheme: "superhuman://", verifiedOn: "2026-08-05", symbol: "hare", category: .mail),
        Entry(name: "HEY", scheme: "hey://", verifiedOn: "2026-08-05", symbol: "tray.full", category: .mail),
        // AI & chat
        Entry(name: "ChatGPT", scheme: "chatgpt://", verifiedOn: "2026-08-05", symbol: "sparkles", category: .ai),
        Entry(name: "Claude", scheme: "claude://", verifiedOn: "2026-08-05", symbol: "sparkle", category: .ai),
        Entry(name: "Gemini", scheme: "", verifiedOn: "", symbol: "wand.and.sparkles", category: .ai),
        Entry(name: "Grok", scheme: "", verifiedOn: "", symbol: "brain", category: .ai),
        Entry(name: "Perplexity", scheme: "", verifiedOn: "", symbol: "questionmark.circle", category: .ai),
        Entry(name: "Copilot", scheme: "", verifiedOn: "", symbol: "cpu", category: .ai),
        Entry(name: "DeepSeek", scheme: "deepseek://", verifiedOn: "2026-08-05", symbol: "magnifyingglass.circle", category: .ai),
        Entry(name: "Meta AI", scheme: "", verifiedOn: "", symbol: "infinity", category: .ai),
        Entry(name: "Character.AI", scheme: "", verifiedOn: "", symbol: "theatermasks", category: .ai),
        Entry(name: "Replika", scheme: "", verifiedOn: "", symbol: "person.wave.2", category: .ai),
        // News & reading
        Entry(name: "Apple News", scheme: "", verifiedOn: "", symbol: "newspaper", category: .news),
        Entry(name: "Substack", scheme: "substack://", verifiedOn: "2026-08-05", symbol: "envelope.open", category: .news),
        Entry(name: "Medium", scheme: "medium://", verifiedOn: "2026-08-05", symbol: "text.justify.left", category: .news),
        Entry(name: "Pocket", scheme: "", verifiedOn: "", symbol: "bookmark", category: .news),
        Entry(name: "Apple Books", scheme: "ibooks://", verifiedOn: "2026-08-05", symbol: "book.fill", category: .news),
        Entry(name: "NYT", scheme: "nytimes://", verifiedOn: "2026-08-05", symbol: "newspaper.fill", category: .news),
        Entry(name: "BBC News", scheme: "", verifiedOn: "", symbol: "globe.europe.africa", category: .news),
        Entry(name: "Flipboard", scheme: "flipboard://", verifiedOn: "2026-08-05", symbol: "square.stack", category: .news),
        Entry(name: "Feedly", scheme: "feedly://", verifiedOn: "2026-08-05", symbol: "list.bullet.rectangle", category: .news),
        Entry(name: "Kindle", scheme: "kindle://", verifiedOn: "2026-08-05", symbol: "book", category: .news),
        Entry(name: "Wikipedia", scheme: "wikipedia://", verifiedOn: "2026-08-05", symbol: "character.book.closed", category: .news),
        Entry(name: "Washington Post", scheme: "", verifiedOn: "", symbol: "building.columns", category: .news),
        Entry(name: "The Guardian", scheme: "", verifiedOn: "", symbol: "eye", category: .news),
        Entry(name: "Libby", scheme: "", verifiedOn: "", symbol: "books.vertical", category: .news),
        Entry(name: "Google News", scheme: "googlenews://", verifiedOn: "2026-08-05", symbol: "doc.richtext", category: .news),
        Entry(name: "CNN", scheme: "cnn://", verifiedOn: "2026-08-05", symbol: "bolt.horizontal.circle", category: .news),
        Entry(name: "Reuters", scheme: "", verifiedOn: "", symbol: "globe.desk", category: .news),
        Entry(name: "AP News", scheme: "", verifiedOn: "", symbol: "antenna.radiowaves.left.and.right.circle", category: .news),
        Entry(name: "Bloomberg", scheme: "bloomberg://", verifiedOn: "2026-08-05", symbol: "chart.bar.xaxis", category: .news),
        Entry(name: "WSJ", scheme: "", verifiedOn: "", symbol: "newspaper.circle.fill", category: .news),
        Entry(name: "Financial Times", scheme: "", verifiedOn: "", symbol: "chart.line.downtrend.xyaxis", category: .news),
        Entry(name: "NPR", scheme: "", verifiedOn: "", symbol: "waveform.circle", category: .news),
        Entry(name: "Al Jazeera", scheme: "aljazeera://", verifiedOn: "2026-08-05", symbol: "globe.central.south.asia", category: .news),
        Entry(name: "Sky News", scheme: "skynews://", verifiedOn: "2026-08-05", symbol: "cloud.sun", category: .news),
        Entry(name: "Ground News", scheme: "", verifiedOn: "", symbol: "square.split.2x1", category: .news),
        Entry(name: "SmartNews", scheme: "smartnews://", verifiedOn: "2026-08-05", symbol: "rectangle.3.group", category: .news),
        Entry(name: "News Break", scheme: "newsbreak://", verifiedOn: "2026-08-05", symbol: "dot.radiowaves.up.forward", category: .news),
        Entry(name: "Fox News", scheme: "", verifiedOn: "", symbol: "flag.circle", category: .news),
        Entry(name: "Newsmax", scheme: "", verifiedOn: "", symbol: "bubble.left.and.exclamationmark.bubble.right", category: .news),
        Entry(name: "MSNBC", scheme: "", verifiedOn: "", symbol: "chart.bar.doc.horizontal", category: .news),
        Entry(name: "Politico", scheme: "", verifiedOn: "", symbol: "building.columns.circle", category: .news),
        Entry(name: "The Hill", scheme: "", verifiedOn: "", symbol: "text.redaction", category: .news),
        // Games
        Entry(name: "Clash of Clans", scheme: "clashofclans://", verifiedOn: "2026-08-05", symbol: "shield.fill", category: .games),
        Entry(name: "Words with Friends", scheme: "", verifiedOn: "", symbol: "textformat.abc", category: .games),
        Entry(name: "Roblox", scheme: "roblox://", verifiedOn: "2026-08-05", symbol: "cube.fill", category: .games),
        Entry(name: "Minecraft", scheme: "", verifiedOn: "", symbol: "cube.transparent", category: .games),
        Entry(name: "Candy Crush Saga", scheme: "candycrushsaga://", verifiedOn: "2026-08-05", symbol: "square.grid.3x3.fill", category: .games),
        Entry(name: "Royal Match", scheme: "royalmatch://", verifiedOn: "2026-08-05", symbol: "crown.fill", category: .games),
        Entry(name: "Monopoly Go", scheme: "monopolygo://", verifiedOn: "2026-08-05", symbol: "dollarsign.square", category: .games),
        Entry(name: "Coin Master", scheme: "coinmaster://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle.fill", category: .games),
        Entry(name: "Gardenscapes", scheme: "", verifiedOn: "", symbol: "leaf.fill", category: .games),
        Entry(name: "Homescapes", scheme: "homescapes://", verifiedOn: "2026-08-05", symbol: "house.fill", category: .games),
        Entry(name: "Toon Blast", scheme: "toonblast://", verifiedOn: "2026-08-05", symbol: "burst.fill", category: .games),
        Entry(name: "Township", scheme: "township://", verifiedOn: "2026-08-05", symbol: "building.2.fill", category: .games),
        Entry(name: "Hay Day", scheme: "hayday://", verifiedOn: "2026-08-05", symbol: "carrot", category: .games),
        Entry(name: "Clash Royale", scheme: "clashroyale://", verifiedOn: "2026-08-05", symbol: "shield.lefthalf.filled", category: .games),
        Entry(name: "Brawl Stars", scheme: "brawlstars://", verifiedOn: "2026-08-05", symbol: "star.fill", category: .games),
        Entry(name: "Pokémon GO", scheme: "pokemongo://", verifiedOn: "2026-08-05", symbol: "location.circle.fill", category: .games),
        Entry(name: "Genshin Impact", scheme: "", verifiedOn: "", symbol: "wind", category: .games),
        Entry(name: "Honkai Star Rail", scheme: "honkaistarrail://", verifiedOn: "2026-08-05", symbol: "moon.stars.fill", category: .games),
        Entry(name: "Marvel Snap", scheme: "marvelsnap://", verifiedOn: "2026-08-05", symbol: "bolt.fill", category: .games),
        Entry(name: "Dice Dreams", scheme: "", verifiedOn: "", symbol: "dice.fill", category: .games),
        Entry(name: "Solitaire Grand Harvest", scheme: "", verifiedOn: "", symbol: "suit.spade.fill", category: .games),
        Entry(name: "Bingo Blitz", scheme: "bingoblitz://", verifiedOn: "2026-08-05", symbol: "circle.grid.3x3.fill", category: .games),
        Entry(name: "8 Ball Pool", scheme: "", verifiedOn: "", symbol: "8.circle.fill", category: .games),
        Entry(name: "Chess.com", scheme: "", verifiedOn: "", symbol: "checkerboard.rectangle", category: .games),
        Entry(name: "NYT Games", scheme: "", verifiedOn: "", symbol: "puzzlepiece.fill", category: .games),
        Entry(name: "Subway Surfers", scheme: "subwaysurfers://", verifiedOn: "2026-08-05", symbol: "figure.run", category: .games),
        Entry(name: "Fortnite", scheme: "", verifiedOn: "", symbol: "flag.checkered", category: .games),
        Entry(name: "Call of Duty Mobile", scheme: "", verifiedOn: "", symbol: "scope", category: .games),
        Entry(name: "PUBG Mobile", scheme: "", verifiedOn: "", symbol: "binoculars.fill", category: .games),
        Entry(name: "Free Fire", scheme: "freefire://", verifiedOn: "2026-08-05", symbol: "bolt.circle.fill", category: .games),
        Entry(name: "Among Us", scheme: "amongus://", verifiedOn: "2026-08-05", symbol: "person.fill.questionmark", category: .games),
        // Shopping
        Entry(name: "Amazon", scheme: "com.amazon.mobile.shopping://", verifiedOn: "2026-08-05", symbol: "cart", category: .shopping),
        Entry(name: "eBay", scheme: "ebay://", verifiedOn: "2026-08-05", symbol: "tag", category: .shopping),
        Entry(name: "Temu", scheme: "", verifiedOn: "", symbol: "bag", category: .shopping),
        Entry(name: "Shein", scheme: "", verifiedOn: "", symbol: "bag.fill", category: .shopping),
        Entry(name: "Walmart", scheme: "walmart://", verifiedOn: "2026-08-05", symbol: "cart.fill", category: .shopping),
        Entry(name: "Etsy", scheme: "etsy://", verifiedOn: "2026-08-05", symbol: "scissors", category: .shopping),
        Entry(name: "Target", scheme: "target://", verifiedOn: "2026-08-05", symbol: "target", category: .shopping),
        Entry(name: "AliExpress", scheme: "aliexpress://", verifiedOn: "2026-08-05", symbol: "shippingbox.fill", category: .shopping),
        Entry(name: "Poshmark", scheme: "poshmark://", verifiedOn: "2026-08-05", symbol: "tshirt", category: .shopping),
        Entry(name: "Depop", scheme: "depop://", verifiedOn: "2026-08-05", symbol: "tshirt.fill", category: .shopping),
        Entry(name: "Vinted", scheme: "", verifiedOn: "", symbol: "hanger", category: .shopping),
        Entry(name: "Mercari", scheme: "", verifiedOn: "", symbol: "shippingbox", category: .shopping),
        Entry(name: "StockX", scheme: "stockx://", verifiedOn: "2026-08-05", symbol: "bag.circle", category: .shopping),
        Entry(name: "ASOS", scheme: "", verifiedOn: "", symbol: "tshirt.circle", category: .shopping),
        Entry(name: "Zara", scheme: "zara://", verifiedOn: "2026-08-05", symbol: "bag.circle.fill", category: .shopping),
        Entry(name: "H&M", scheme: "", verifiedOn: "", symbol: "tag.circle", category: .shopping),
        Entry(name: "Best Buy", scheme: "", verifiedOn: "", symbol: "desktopcomputer", category: .shopping),
        Entry(name: "Costco", scheme: "costco://", verifiedOn: "2026-08-05", symbol: "cart.circle", category: .shopping),
        Entry(name: "Wayfair", scheme: "", verifiedOn: "", symbol: "sofa", category: .shopping),
        Entry(name: "Sephora", scheme: "", verifiedOn: "", symbol: "paintbrush.pointed", category: .shopping),
        // Finance & trading
        Entry(name: "Venmo", scheme: "venmo://", verifiedOn: "2026-08-05", symbol: "arrow.left.arrow.right.circle", category: .finance),
        Entry(name: "PayPal", scheme: "paypal://", verifiedOn: "2026-08-05", symbol: "creditcard", category: .finance),
        Entry(name: "Cash App", scheme: "squarecash://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle", category: .finance),
        Entry(name: "Coinbase", scheme: "com.coinbase.consumer://", verifiedOn: "2026-08-05", symbol: "bitcoinsign.circle", category: .finance),
        Entry(name: "Robinhood", scheme: "robinhood://", verifiedOn: "2026-08-05", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Revolut", scheme: "revolut://", verifiedOn: "2026-08-05", symbol: "creditcard.circle", category: .finance),
        Entry(name: "Binance", scheme: "", verifiedOn: "", symbol: "bitcoinsign.square", category: .finance),
        Entry(name: "Crypto.com", scheme: "", verifiedOn: "", symbol: "bitcoinsign.circle.fill", category: .finance),
        Entry(name: "Webull", scheme: "", verifiedOn: "", symbol: "chart.bar.fill", category: .finance),
        Entry(name: "E*TRADE", scheme: "etrade://", verifiedOn: "2026-08-05", symbol: "chart.xyaxis.line", category: .finance),
        Entry(name: "Fidelity", scheme: "fidelity://", verifiedOn: "2026-08-05", symbol: "building.columns.fill", category: .finance),
        Entry(name: "Monzo", scheme: "", verifiedOn: "", symbol: "banknote", category: .finance),
        // Sports
        Entry(name: "ESPN", scheme: "sportscenter://", verifiedOn: "2026-08-05", symbol: "sportscourt", category: .sports),
        Entry(name: "NBA", scheme: "", verifiedOn: "", symbol: "basketball", category: .sports),
        Entry(name: "NFL", scheme: "", verifiedOn: "", symbol: "football", category: .sports),
        Entry(name: "The Athletic", scheme: "theathletic://", verifiedOn: "2026-08-05", symbol: "newspaper.circle", category: .sports),
        Entry(name: "Bleacher Report", scheme: "", verifiedOn: "", symbol: "megaphone", category: .sports),
        Entry(name: "Sofascore", scheme: "", verifiedOn: "", symbol: "list.number", category: .sports),
        Entry(name: "FotMob", scheme: "fotmob://", verifiedOn: "2026-08-05", symbol: "soccerball", category: .sports),
        Entry(name: "theScore", scheme: "thescore://", verifiedOn: "2026-08-05", symbol: "list.star", category: .sports),
        // Gambling & prediction
        Entry(name: "DraftKings", scheme: "", verifiedOn: "", symbol: "crown", category: .gambling),
        Entry(name: "FanDuel", scheme: "", verifiedOn: "", symbol: "flag.2.crossed", category: .gambling),
        Entry(name: "bet365", scheme: "", verifiedOn: "", symbol: "number.circle", category: .gambling),
        Entry(name: "Stake", scheme: "", verifiedOn: "", symbol: "dollarsign.arrow.circlepath", category: .gambling),
        Entry(name: "BetMGM", scheme: "", verifiedOn: "", symbol: "die.face.5", category: .gambling),
        Entry(name: "Caesars", scheme: "", verifiedOn: "", symbol: "laurel.leading", category: .gambling),
        Entry(name: "ESPN Bet", scheme: "", verifiedOn: "", symbol: "sportscourt.fill", category: .gambling),
        Entry(name: "Fanatics", scheme: "", verifiedOn: "", symbol: "megaphone.fill", category: .gambling),
        Entry(name: "PrizePicks", scheme: "", verifiedOn: "", symbol: "trophy", category: .gambling),
        Entry(name: "Underdog", scheme: "", verifiedOn: "", symbol: "pawprint", category: .gambling),
        Entry(name: "Sleeper", scheme: "sleeper://", verifiedOn: "2026-08-05", symbol: "moon.zzz", category: .gambling),
        Entry(name: "Polymarket", scheme: "polymarket://", verifiedOn: "2026-08-05", symbol: "chart.pie", category: .gambling),
        Entry(name: "Kalshi", scheme: "kalshi://", verifiedOn: "2026-08-05", symbol: "percent", category: .gambling),
        // Dating
        Entry(name: "Tinder", scheme: "tinder://", verifiedOn: "2026-08-05", symbol: "flame", category: .dating),
        Entry(name: "Hinge", scheme: "hinge://", verifiedOn: "2026-08-05", symbol: "heart", category: .dating),
        Entry(name: "Bumble", scheme: "bumble://", verifiedOn: "2026-08-05", symbol: "heart.circle", category: .dating),
        Entry(name: "Grindr", scheme: "grindr://", verifiedOn: "2026-08-05", symbol: "mappin.circle", category: .dating),
        Entry(name: "OkCupid", scheme: "okcupid://", verifiedOn: "2026-08-05", symbol: "checkmark.circle", category: .dating),
        Entry(name: "Match", scheme: "", verifiedOn: "", symbol: "flame.circle", category: .dating),
        Entry(name: "Feeld", scheme: "feeld://", verifiedOn: "2026-08-05", symbol: "heart.text.square", category: .dating),
        Entry(name: "Raya", scheme: "raya://", verifiedOn: "2026-08-05", symbol: "star.circle", category: .dating),
        Entry(name: "Coffee Meets Bagel", scheme: "", verifiedOn: "", symbol: "cup.and.saucer", category: .dating),
        Entry(name: "Happn", scheme: "", verifiedOn: "", symbol: "figure.walk.circle", category: .dating),
        Entry(name: "Scruff", scheme: "", verifiedOn: "", symbol: "person.circle.fill", category: .dating),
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
        Entry(name: "Grubhub", scheme: "", verifiedOn: "", symbol: "takeoutbag.and.cup.and.straw.fill", category: .delivery),
        Entry(name: "Postmates", scheme: "postmates://", verifiedOn: "2026-08-05", symbol: "shippingbox.circle", category: .delivery),
        Entry(name: "Seamless", scheme: "", verifiedOn: "", symbol: "menucard", category: .delivery),
        Entry(name: "Wolt", scheme: "", verifiedOn: "", symbol: "bicycle.circle", category: .delivery),
        Entry(name: "Zomato", scheme: "zomato://", verifiedOn: "2026-08-05", symbol: "cup.and.saucer.fill", category: .delivery),
        Entry(name: "Swiggy", scheme: "swiggy://", verifiedOn: "2026-08-05", symbol: "scooter", category: .delivery),
        Entry(name: "Starbucks", scheme: "starbucks://", verifiedOn: "2026-08-05", symbol: "mug.fill", category: .delivery),
        // Browsing & lurking
        Entry(name: "Zillow", scheme: "zillow://", verifiedOn: "2026-08-05", symbol: "house.circle", category: .browsing),
        Entry(name: "Redfin", scheme: "redfin://", verifiedOn: "2026-08-05", symbol: "building.2.crop.circle", category: .browsing),
        Entry(name: "Rightmove", scheme: "rightmove://", verifiedOn: "2026-08-05", symbol: "key", category: .browsing),
        Entry(name: "Autotrader", scheme: "", verifiedOn: "", symbol: "car", category: .browsing),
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
