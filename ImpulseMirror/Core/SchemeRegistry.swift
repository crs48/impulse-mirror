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
/// 0061 grew it from 33 apps to ~190 across 16 categories, and 0088 added 47
/// **universal-link** entries: an entry's address may be a custom scheme or an
/// https URL, and `Entry.isUniversalLink` is how consumers tell. Two rules came
/// with that size:
///
/// 1. **Every address is confirmed on a device before it ships** — scheme and
///    universal link alike. Schemes are undocumented by nature and drift
///    between app versions; a universal link is at least published (the app's
///    AASA file names it), but whether the app actually opens is still only
///    knowable by tapping with the app installed. Community lists and AASA
///    probes are where candidates come from; the device is what makes them
///    entries.
/// 2. **`target.open_failed` and `target.ul_open_failed` are how we hear about
///    drift afterwards.** An address that stops working is recorded in the
///    failure ledger and shows up as a rate in the weekly runbook. Nothing here
///    promises an address still works — only that it did when it was added.
///
/// Every app carries its **own** SF Symbol, chosen for the app rather than its
/// category (0061, second pass — symbols are the design). Symbols are distinct
/// across the whole catalog — `testEveryEntryHasItsOwnSymbol` enforces it, so
/// the claim cannot rot the way a counted one would — and every name was
/// validated against the installed SF Symbols catalog at authoring time.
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
        /// The app's launch address — a custom scheme (`reddit://`) or, since
        /// 0088, a universal link (`https://apnews.com/`). Never empty: an app
        /// whose address nobody has confirmed is not an entry, it is a line in
        /// the wishlist below. A catalog entry is a promise that tapping
        /// "Open" opens something.
        ///
        /// The two kinds launch differently and the launcher branches on this
        /// (`TargetLauncher`): an https address must go through
        /// `.universalLinksOnly`, because a plain open with the app missing
        /// would bounce to Safari and report *success* — stranding the user on
        /// a website and silencing the failure ledger. An entry is one or the
        /// other; `isUniversalLink` is the shared answer, so consumers never
        /// re-derive it by prefix.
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
        /// Addresses this app used to ship under, kept so a rekey does not
        /// orphan anyone's data. `Target.urlScheme` is the join key between a
        /// user's rows and the catalog; when an entry's address changes (Apple
        /// News died as `applenews://` and returned as a universal link), a
        /// target created under the old address would otherwise stop matching
        /// — the picker would show two rows, tracking would mint a second
        /// UUID, and the Shortcuts automation pinned to the first one (0065:
        /// UUIDs are forever) would point at an orphan. `MirrorCreation.track`
        /// and the picker both consult this list; `track` also heals the
        /// stored address forward, since the old one is dead by definition —
        /// and a future CloudKit dedupe pass must canonicalize through this
        /// list too, since a healed device and an unhealed one hold different
        /// keys for the same app until both have tapped (see CLAUDE.md's
        /// sync-readiness rules).
        var formerSchemes: [String] = []

        /// Whether `scheme` is a universal link rather than a custom scheme —
        /// the field name is 0061's, kept because renaming it would touch
        /// every entry to say nothing new.
        var isUniversalLink: Bool { SchemeRegistry.isUniversalLink(scheme) }
    }

    /// Whether `address` is a universal link. The one place prefix knowledge
    /// lives (0088): `Entry.isUniversalLink`, the launcher, and the failure
    /// ledger all answer through here. Case-insensitive, because RFC 3986
    /// schemes compare case-insensitively and a grandfathered pre-0059 row can
    /// hold anything its user once typed.
    static func isUniversalLink(_ address: String) -> Bool {
        let lower = address.lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://")
    }

    /// The live address for a stored one: the address itself for current
    /// entries, the healed replacement when `stored` is an address the catalog
    /// has since rekeyed (0088). This is what makes a rekey safe for a user
    /// who never re-taps the row: `TargetLauncher` resolves through here on
    /// every launch, so a Target still storing Apple News's dead
    /// `applenews://` opens the live universal link anyway.
    static func liveAddress(for stored: String) -> String {
        rekeyedAddresses[stored] ?? stored
    }

    /// Former address → live address, both normalized. Built once: the catalog
    /// cannot change while the process runs.
    private static let rekeyedAddresses: [String: String] = {
        var map: [String: String] = [:]
        for entry in known {
            for old in entry.formerSchemes {
                map[normalize(old)] = normalize(entry.scheme)
            }
        }
        return map
    }()

    /// Well-known launch addresses for common apps (0001, expanded 0061,
    /// universal links in 0088). Neither kind is guaranteed to keep working —
    /// schemes drift with app updates, vendors reshuffle their AASA claims —
    /// and the failed open becomes a `target.open_failed` /
    /// `target.ul_open_failed` ledger row rather than a silently dead button.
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
        Entry(name: "Skool", scheme: "https://www.skool.com/", verifiedOn: "2026-08-17", symbol: "graduationcap", category: .social),
        // Video & streaming
        Entry(name: "YouTube", scheme: "youtube://", verifiedOn: "2026-08-05", symbol: "play.rectangle", category: .video),
        Entry(name: "Netflix", scheme: "nflx://", verifiedOn: "2026-08-05", symbol: "film.fill", category: .video),
        Entry(name: "Twitch", scheme: "twitch://", verifiedOn: "2026-08-05", symbol: "gamecontroller.fill", category: .video),
        Entry(name: "Disney+", scheme: "disneyplus://", verifiedOn: "2026-08-05", symbol: "sparkles.tv", category: .video),
        Entry(name: "Hulu", scheme: "hulu://", verifiedOn: "2026-08-05", symbol: "tv", category: .video),
        Entry(name: "Vimeo", scheme: "vimeo://", verifiedOn: "2026-08-05", symbol: "video", category: .video),
        Entry(name: "Apple TV", scheme: "videos://", verifiedOn: "2026-08-05", symbol: "appletv", category: .video),
        Entry(name: "Prime Video", scheme: "aiv://", verifiedOn: "2026-08-05", symbol: "play.tv", category: .video),
        Entry(name: "Crunchyroll", scheme: "crunchyroll://", verifiedOn: "2026-08-05", symbol: "popcorn", category: .video),
        Entry(name: "Plex", scheme: "plex://", verifiedOn: "2026-08-05", symbol: "server.rack", category: .video),
        Entry(name: "Peacock", scheme: "peacock://", verifiedOn: "2026-08-05", symbol: "play.circle", category: .video),
        Entry(name: "Kick", scheme: "kick://", verifiedOn: "2026-08-05", symbol: "dot.radiowaves.left.and.right", category: .video),
        Entry(name: "Tubi", scheme: "tubitv://", verifiedOn: "2026-08-05", symbol: "play.rectangle.on.rectangle", category: .video),
        Entry(name: "Max", scheme: "https://play.max.com/", verifiedOn: "2026-08-17", symbol: "play.square.fill", category: .video),
        Entry(name: "Paramount+", scheme: "https://www.paramountplus.com/", verifiedOn: "2026-08-17", symbol: "mountain.2.fill", category: .video),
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
        Entry(name: "Amazon Music", scheme: "https://music.amazon.com/", verifiedOn: "2026-08-17", symbol: "waveform.circle", category: .music),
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
        Entry(name: "GroupMe", scheme: "groupme://", verifiedOn: "2026-08-05", symbol: "person.2.circle", category: .messaging),
        Entry(name: "LINE", scheme: "https://line.me/R/nv/chat", verifiedOn: "2026-08-17", symbol: "phone.bubble.fill", category: .messaging),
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
        // The first universal-link entry (0061 late addition): the IPA
        // (ai.x.GrokApp) declares no CFBundleURLSchemes, only an associated
        // domain. The general mechanics live on `Entry.scheme`'s doc.
        Entry(name: "Grok", scheme: "https://grok.com", verifiedOn: "2026-08-06", symbol: "atom", category: .ai),
        Entry(name: "Gemini", scheme: "https://gemini.google.com/app/download/mobile", verifiedOn: "2026-08-17", symbol: "wand.and.stars", category: .ai),
        Entry(name: "Perplexity", scheme: "https://www.perplexity.ai/search", verifiedOn: "2026-08-17", symbol: "magnifyingglass", category: .ai),
        Entry(name: "Copilot", scheme: "https://copilot.microsoft.com/tasks", verifiedOn: "2026-08-17", symbol: "circle.dashed", category: .ai),
        Entry(name: "Meta AI", scheme: "https://www.meta.ai/", verifiedOn: "2026-08-17", symbol: "infinity", category: .ai),
        Entry(name: "Character.AI", scheme: "https://character.ai/profile/", verifiedOn: "2026-08-17", symbol: "theatermasks", category: .ai),
        Entry(name: "Replika", scheme: "https://replika.com/chat", verifiedOn: "2026-08-17", symbol: "face.smiling", category: .ai),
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
        Entry(name: "Apple News", scheme: "https://news.apple.com/", verifiedOn: "2026-08-17", symbol: "apple.logo", category: .news, formerSchemes: ["applenews://"]),
        Entry(name: "AP News", scheme: "https://apnews.com/", verifiedOn: "2026-08-17", symbol: "a.circle", category: .news),
        Entry(name: "Reuters", scheme: "https://www.reuters.com/", verifiedOn: "2026-08-17", symbol: "globe", category: .news),
        Entry(name: "Washington Post", scheme: "https://www.washingtonpost.com/", verifiedOn: "2026-08-17", symbol: "building.columns", category: .news),
        Entry(name: "The Guardian", scheme: "https://www.theguardian.com/", verifiedOn: "2026-08-17", symbol: "shield", category: .news),
        Entry(name: "WSJ", scheme: "https://www.wsj.com/market-data/quotes", verifiedOn: "2026-08-17", symbol: "doc.text", category: .news),
        Entry(name: "Financial Times", scheme: "https://www.ft.com/video/", verifiedOn: "2026-08-17", symbol: "sterlingsign.circle", category: .news),
        Entry(name: "Ground News", scheme: "https://ground.news/top", verifiedOn: "2026-08-17", symbol: "globe.americas", category: .news),
        Entry(name: "Newsmax", scheme: "https://www.newsmaxtv.com/", verifiedOn: "2026-08-17", symbol: "n.circle", category: .news),
        Entry(name: "Libby", scheme: "https://libbyapp.com/", verifiedOn: "2026-08-17", symbol: "books.vertical", category: .news),
        Entry(name: "Fox News", scheme: "https://www.foxnews.com/", verifiedOn: "2026-08-17", symbol: "f.circle", category: .news),
        Entry(name: "NPR", scheme: "https://www.npr.org/sections/news", verifiedOn: "2026-08-17", symbol: "radio.fill", category: .news),
        Entry(name: "CNBC", scheme: "https://www.cnbc.com/apps/news/", verifiedOn: "2026-08-17", symbol: "banknote", category: .news),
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
        Entry(name: "Chess.com", scheme: "https://www.chess.com/home", verifiedOn: "2026-08-17", symbol: "checkerboard.rectangle", category: .games),
        Entry(name: "NYT Games", scheme: "https://www.nytimes.com/crosswords", verifiedOn: "2026-08-17", symbol: "squareshape.split.3x3", category: .games),
        Entry(name: "Fortnite", scheme: "https://www.fortnite.com/play/", verifiedOn: "2026-08-17", symbol: "umbrella", category: .games),
        // Shopping
        Entry(name: "Amazon", scheme: "com.amazon.mobile.shopping://", verifiedOn: "2026-08-05", symbol: "cart", category: .shopping),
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
        Entry(name: "Vinted", scheme: "https://www.vinted.co.uk/", verifiedOn: "2026-08-17", symbol: "handbag", category: .shopping),
        Entry(name: "Mercari", scheme: "https://www.mercari.com/", verifiedOn: "2026-08-17", symbol: "shippingbox", category: .shopping),
        Entry(name: "H&M", scheme: "https://www2.hm.com/", verifiedOn: "2026-08-17", symbol: "h.square", category: .shopping),
        Entry(name: "Sephora", scheme: "https://www.sephora.com/", verifiedOn: "2026-08-17", symbol: "paintbrush.pointed", category: .shopping),
        Entry(name: "Wayfair", scheme: "https://www.wayfair.com/", verifiedOn: "2026-08-17", symbol: "sofa", category: .shopping),
        Entry(name: "Best Buy", scheme: "https://www.bestbuy.com/", verifiedOn: "2026-08-17", symbol: "cart.circle.fill", category: .shopping),
        Entry(name: "ASOS", scheme: "https://www.asos.com/search/", verifiedOn: "2026-08-17", symbol: "a.square", category: .shopping),
        // Finance & trading
        Entry(name: "Venmo", scheme: "venmo://", verifiedOn: "2026-08-05", symbol: "arrow.left.arrow.right.circle", category: .finance),
        Entry(name: "PayPal", scheme: "paypal://", verifiedOn: "2026-08-05", symbol: "creditcard", category: .finance),
        Entry(name: "Cash App", scheme: "squarecash://", verifiedOn: "2026-08-05", symbol: "dollarsign.circle", category: .finance),
        Entry(name: "Coinbase", scheme: "com.coinbase.consumer://", verifiedOn: "2026-08-05", symbol: "bitcoinsign.circle", category: .finance),
        Entry(name: "Robinhood", scheme: "robinhood://", verifiedOn: "2026-08-05", symbol: "chart.line.uptrend.xyaxis", category: .finance),
        Entry(name: "Revolut", scheme: "revolut://", verifiedOn: "2026-08-05", symbol: "creditcard.circle", category: .finance),
        Entry(name: "E*TRADE", scheme: "etrade://", verifiedOn: "2026-08-05", symbol: "chart.xyaxis.line", category: .finance),
        Entry(name: "Fidelity", scheme: "fidelity://", verifiedOn: "2026-08-05", symbol: "building.columns.fill", category: .finance),
        Entry(name: "Webull", scheme: "https://act.webull.com/", verifiedOn: "2026-08-17", symbol: "chart.bar", category: .finance),
        Entry(name: "Monzo", scheme: "https://monzo.com/app", verifiedOn: "2026-08-17", symbol: "creditcard.fill", category: .finance),
        // Sports
        Entry(name: "ESPN", scheme: "sportscenter://", verifiedOn: "2026-08-05", symbol: "sportscourt", category: .sports),
        Entry(name: "The Athletic", scheme: "theathletic://", verifiedOn: "2026-08-05", symbol: "newspaper.circle", category: .sports),
        Entry(name: "FotMob", scheme: "fotmob://", verifiedOn: "2026-08-05", symbol: "soccerball", category: .sports),
        Entry(name: "theScore", scheme: "thescore://", verifiedOn: "2026-08-05", symbol: "list.star", category: .sports),
        Entry(name: "NBA", scheme: "https://www.nba.com/standings", verifiedOn: "2026-08-17", symbol: "basketball", category: .sports),
        Entry(name: "NFL", scheme: "https://www.nfl.com/scores", verifiedOn: "2026-08-17", symbol: "football", category: .sports),
        // Gambling & prediction
        Entry(name: "Sleeper", scheme: "sleeper://", verifiedOn: "2026-08-05", symbol: "moon.zzz", category: .gambling),
        Entry(name: "Polymarket", scheme: "polymarket://", verifiedOn: "2026-08-05", symbol: "chart.pie", category: .gambling),
        Entry(name: "Kalshi", scheme: "kalshi://", verifiedOn: "2026-08-05", symbol: "percent", category: .gambling),
        Entry(name: "DraftKings", scheme: "https://sportsbook.draftkings.com/", verifiedOn: "2026-08-17", symbol: "crown", category: .gambling),
        Entry(name: "FanDuel", scheme: "https://sportsbook.fanduel.com/", verifiedOn: "2026-08-17", symbol: "trophy", category: .gambling),
        Entry(name: "bet365", scheme: "https://www.bet365.com/", verifiedOn: "2026-08-17", symbol: "checkmark.seal", category: .gambling),
        Entry(name: "PrizePicks", scheme: "https://app.prizepicks.com/", verifiedOn: "2026-08-17", symbol: "arrow.up.arrow.down.circle", category: .gambling),
        // Dating
        Entry(name: "Tinder", scheme: "tinder://", verifiedOn: "2026-08-05", symbol: "flame", category: .dating),
        Entry(name: "Hinge", scheme: "hinge://", verifiedOn: "2026-08-05", symbol: "heart", category: .dating),
        Entry(name: "Bumble", scheme: "bumble://", verifiedOn: "2026-08-05", symbol: "heart.circle", category: .dating),
        Entry(name: "Grindr", scheme: "grindr://", verifiedOn: "2026-08-05", symbol: "mappin.circle", category: .dating),
        Entry(name: "OkCupid", scheme: "okcupid://", verifiedOn: "2026-08-05", symbol: "checkmark.circle", category: .dating),
        Entry(name: "Feeld", scheme: "feeld://", verifiedOn: "2026-08-05", symbol: "heart.text.square", category: .dating),
        Entry(name: "Raya", scheme: "raya://", verifiedOn: "2026-08-05", symbol: "star.circle", category: .dating),
        Entry(name: "Happn", scheme: "https://www.happn.com/hub", verifiedOn: "2026-08-17", symbol: "figure.walk", category: .dating),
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
        Entry(name: "Grubhub", scheme: "https://www.grubhub.com/", verifiedOn: "2026-08-17", symbol: "takeoutbag.and.cup.and.straw.fill", category: .delivery),
        Entry(name: "Seamless", scheme: "https://www.seamless.com/", verifiedOn: "2026-08-17", symbol: "bag.fill", category: .delivery),
        Entry(name: "Wolt", scheme: "https://wolt.com/discovery", verifiedOn: "2026-08-17", symbol: "box.truck", category: .delivery),
        // Browsing & lurking
        Entry(name: "Zillow", scheme: "zillow://", verifiedOn: "2026-08-05", symbol: "house.circle", category: .browsing),
        Entry(name: "Redfin", scheme: "redfin://", verifiedOn: "2026-08-05", symbol: "building.2.crop.circle", category: .browsing),
        Entry(name: "Rightmove", scheme: "rightmove://", verifiedOn: "2026-08-05", symbol: "key", category: .browsing),
        Entry(name: "Autotrader", scheme: "https://www.autotrader.com/", verifiedOn: "2026-08-17", symbol: "car", category: .browsing),
    ]

    // MARK: - Wanted, once someone finds a scheme
    //
    // Apps worth mirroring whose URL scheme is not public and did not answer to
    // a name-guess on device (audit of 2026-08-05). They are here
    // rather than shipped because a catalog entry is a promise that tapping
    // "Open" opens something, and an entry with no scheme quietly is not.
    //
    // The scheme beside each name is the candidate that was TRIED AND FAILED,
    // recorded so nobody spends the same guess twice. Two promotion routes
    // (0088): check the app's AASA for a universal link first (Apple's mirror
    // at app-site-association.cdn-apple.com/a/v1/<domain> is the copy iOS
    // reads, and it ignores the vendor's bot walls), and only then the IPA
    // route for a scheme (Apple Configurator downloads it to a Mac; read
    // CFBundleURLSchemes out of Info.plist). Either way, confirm it opens the
    // app on a device, then move the line up with today's date on it.
    //
    // What remains here after 0088's sweep is here for a reason rather than an
    // oversight: mobile games route deep links through attribution SDKs
    // (Branch, AppsFlyer) instead of first-party AASA, so a game with no
    // scheme and no AASA claim is closed, not pending; and the rest publish
    // either nothing or only share/auth-token links a bare "open the app" tap
    // cannot use.
    //
    // Messaging
    //   KakaoTalk                  tried: kakaotalk://
    //     (kakaolink:// and kakaoplus://, from the Kakao SDK docs, failed
    //     the 2026-08-17 device pass; install state was not recorded, so
    //     they are unconfirmed rather than dead. kakaokompassauth:// remains
    //     unguessed.)
    //
    // Mail
    //   Fastmail                   tried: fastmail://
    //
    // News & reading
    //   BBC News                   tried: bbcnews://
    //   MSNBC                      tried: msnbc://
    //   Politico                   tried: politico://
    //   The Hill                   tried: thehill://
    //
    // Games
    //   Words with Friends         tried: WordsWithFriends3://
    //   Minecraft                  tried: minecraft://
    //     (minecraft://openServersTab, from Microsoft's Bedrock deep-link
    //     docs, remains unattempted on a device: the app is paid and unowned.)
    //   Gardenscapes               tried: gardenscapes://
    //   Genshin Impact             tried: genshinimpact://
    //   Dice Dreams                tried: dicedreams://
    //   Solitaire Grand Harvest    tried: solitairegrandharvest://
    //   8 Ball Pool                tried: eightballpool://
    //   Call of Duty Mobile        tried: codmobile://
    //   PUBG Mobile                tried: pubgmobile://
    //
    // Shopping
    //   Temu                       tried: temu://
    //   Shein                      tried: shein://
    //
    // Finance & trading
    //   Binance                    tried: binance://
    //   Crypto.com                 tried: cryptocom://
    //
    // Sports
    //   Bleacher Report            tried: bleacherreport://
    //   Sofascore                  tried: sofascore://
    //
    // Gambling & prediction
    //   Stake                      tried: stake://
    //   BetMGM                     tried: betmgm://
    //   Caesars                    tried: caesars://
    //   ESPN Bet                   tried: espnbet://
    //   Fanatics                   tried: fanatics://
    //   Underdog                   tried: underdog://
    //
    // Dating
    //   Match                      tried: match://
    //   Coffee Meets Bagel         tried: coffeemeetsbagel://
    //   Scruff                     tried: scruff://
    //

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
