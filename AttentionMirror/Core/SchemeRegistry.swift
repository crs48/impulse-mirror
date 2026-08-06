import Foundation

/// Built-in URL schemes for common target apps, used to deep-link the user
/// back after they choose to proceed (0001).
///
/// Since 0059 this list is also the **ceiling**: the custom-app form is gone, so an
/// app that is not here cannot be tracked at all (targets a pre-0059 build created
/// are grandfathered, but no new ones can be made). Adding an app is a code change,
/// and a scheme that drifts is our bug rather than the user's workaround.
enum SchemeRegistry {
    /// Grouping for the add-app pickers (0031) — metadata only; every app gets the
    /// same runtime-generated per-app action regardless of category.
    enum Category: String, CaseIterable {
        case social, video, messaging, news, shopping, dating, other
        var title: String {
            switch self {
            case .social:    return "Social & feed"
            case .video:     return "Video"
            case .messaging: return "Messaging"
            case .news:      return "News & reading"
            case .shopping:  return "Shopping"
            case .dating:    return "Dating"
            case .other:     return "More"
            }
        }
    }

    struct Entry: Identifiable, Hashable {
        var id: String { key }
        /// The frozen, write-once wire token for this app (0061): the value stored
        /// inside users' Shortcuts automations (`TargetAppEntity.id`) and on
        /// `Target.catalogKey`. NEVER change one — a changed key silently breaks
        /// every automation bound to it, and nothing in the build can detect it
        /// (`SchemeRegistryFreezeTests` is the tripwire). A key going stale against
        /// a renamed app is correct, not a bug: it is the slug of the display name
        /// at entry-creation time, kept as a historical token ("x" may outlive
        /// whatever X is called next; that's fine).
        let key: String
        let name: String
        let scheme: String
        let symbol: String
        var category: Category = .other
    }

    /// Well-known custom URL schemes for common apps, used to deep-link the user
    /// back after they choose to proceed (0001) — a metadata head-start only (0031).
    /// These aren't published by Apple and can drift between app versions — `openURL`
    /// just no-ops if a scheme is wrong, so they're worth re-verifying occasionally.
    /// An app not listed here cannot be tracked at all since 0059.
    static let known: [Entry] = [
        // Social & feed
        Entry(key: "instagram", name: "Instagram", scheme: "instagram://",   symbol: "camera", category: .social),
        Entry(key: "tiktok",    name: "TikTok",    scheme: "tiktok://",      symbol: "music.note", category: .social),
        Entry(key: "x",         name: "X",         scheme: "twitter://",     symbol: "bird", category: .social),
        Entry(key: "reddit",    name: "Reddit",    scheme: "reddit://",      symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(key: "facebook",  name: "Facebook",  scheme: "fb://",          symbol: "person.2", category: .social),
        Entry(key: "threads",   name: "Threads",   scheme: "barcelona://",   symbol: "at", category: .social),           // Threads' real internal scheme
        Entry(key: "snapchat",  name: "Snapchat",  scheme: "snapchat://",    symbol: "camera.fill", category: .social),
        Entry(key: "pinterest", name: "Pinterest", scheme: "pinterest://",   symbol: "pin.fill", category: .social),
        Entry(key: "linkedin",  name: "LinkedIn",  scheme: "linkedin://",    symbol: "briefcase.fill", category: .social),
        Entry(key: "tumblr",    name: "Tumblr",    scheme: "tumblr://",      symbol: "text.bubble.fill", category: .social),
        Entry(key: "bereal",    name: "BeReal",    scheme: "bereal://",      symbol: "circle.circle", category: .social),
        // Video
        Entry(key: "youtube",   name: "YouTube",   scheme: "youtube://",     symbol: "play.rectangle", category: .video),
        Entry(key: "netflix",   name: "Netflix",   scheme: "nflx://",        symbol: "film.fill", category: .video),
        Entry(key: "twitch",    name: "Twitch",    scheme: "twitch://",      symbol: "gamecontroller.fill", category: .video),
        Entry(key: "disney-plus", name: "Disney+", scheme: "disneyplus://",  symbol: "sparkles.tv", category: .video),
        Entry(key: "hulu",      name: "Hulu",      scheme: "hulu://",        symbol: "tv", category: .video),
        Entry(key: "spotify",   name: "Spotify",   scheme: "spotify://",     symbol: "headphones", category: .video),
        // Messaging
        Entry(key: "whatsapp",  name: "WhatsApp",  scheme: "whatsapp://",    symbol: "phone.bubble", category: .messaging),
        Entry(key: "messenger", name: "Messenger", scheme: "fb-messenger://", symbol: "ellipsis.message.fill", category: .messaging),
        Entry(key: "telegram",  name: "Telegram",  scheme: "tg://",          symbol: "paperplane.fill", category: .messaging),
        Entry(key: "discord",   name: "Discord",   scheme: "discord://",     symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(key: "slack",     name: "Slack",     scheme: "slack://",       symbol: "number", category: .messaging),
        Entry(key: "imessage",  name: "iMessage",  scheme: "sms://",         symbol: "message.fill", category: .messaging), // Messages has no app-open scheme; sms:// opens it
        // News & reading
        Entry(key: "apple-news", name: "Apple News", scheme: "applenews://", symbol: "newspaper", category: .news),
        Entry(key: "substack",  name: "Substack",  scheme: "substack://",    symbol: "envelope.open", category: .news),
        Entry(key: "medium",    name: "Medium",    scheme: "medium://",      symbol: "text.justify.left", category: .news),
        // Shopping
        Entry(key: "amazon",    name: "Amazon",    scheme: "com.amazon.mobile.shopping://", symbol: "cart", category: .shopping),
        Entry(key: "ebay",      name: "eBay",      scheme: "ebay://",        symbol: "tag", category: .shopping),
        Entry(key: "temu",      name: "Temu",      scheme: "temu://",        symbol: "bag", category: .shopping),
        Entry(key: "shein",     name: "Shein",     scheme: "shein://",       symbol: "bag.fill", category: .shopping),
        // Dating
        Entry(key: "tinder",    name: "Tinder",    scheme: "tinder://",      symbol: "flame", category: .dating),
        Entry(key: "hinge",     name: "Hinge",     scheme: "hinge://",       symbol: "heart", category: .dating),
        Entry(key: "bumble",    name: "Bumble",    scheme: "bumble://",      symbol: "heart.circle", category: .dating),
    ]

    /// Entry lookup by frozen key — the wire-token half of the 0061 contract.
    static func entry(forKey key: String) -> Entry? {
        known.first { $0.key == key }
    }

    /// The frozen key for a stored scheme, used to backfill and stamp
    /// `Target.catalogKey`. Matches the normalized scheme exactly; a target whose
    /// scheme matches no entry (a grandfathered pre-0059 custom app) has no key.
    static func key(forScheme scheme: String) -> String? {
        known.first { $0.scheme == scheme }?.key
    }

    /// Known apps grouped by category, in category order — for the add-app pickers.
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
