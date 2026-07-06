import Foundation

/// Built-in URL schemes for common target apps, used to deep-link the user
/// back after they choose to proceed (0001). Users can also enter a custom
/// scheme when adding a target.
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
        var id: String { scheme.isEmpty ? name : scheme }
        let name: String
        let scheme: String
        let symbol: String
        var category: Category = .other
    }

    /// Well-known custom URL schemes for common apps, used to deep-link the user
    /// back after they choose to proceed (0001) — a metadata head-start only (0031).
    /// These aren't published by Apple and can drift between app versions — `openURL`
    /// just no-ops if a scheme is wrong, so they're worth re-verifying occasionally.
    /// Any app not listed can still be added with a custom or empty scheme (0016/0031).
    static let known: [Entry] = [
        // Social & feed
        Entry(name: "Instagram", scheme: "instagram://",   symbol: "camera", category: .social),
        Entry(name: "TikTok",    scheme: "tiktok://",      symbol: "music.note", category: .social),
        Entry(name: "X",         scheme: "twitter://",     symbol: "bird", category: .social),
        Entry(name: "Reddit",    scheme: "reddit://",      symbol: "bubble.left.and.bubble.right", category: .social),
        Entry(name: "Facebook",  scheme: "fb://",          symbol: "person.2", category: .social),
        Entry(name: "Threads",   scheme: "barcelona://",   symbol: "at", category: .social),           // Threads' real internal scheme
        Entry(name: "Snapchat",  scheme: "snapchat://",    symbol: "camera.fill", category: .social),
        Entry(name: "Pinterest", scheme: "pinterest://",   symbol: "pin.fill", category: .social),
        Entry(name: "LinkedIn",  scheme: "linkedin://",    symbol: "briefcase.fill", category: .social),
        Entry(name: "Tumblr",    scheme: "tumblr://",      symbol: "text.bubble.fill", category: .social),
        Entry(name: "BeReal",    scheme: "bereal://",      symbol: "circle.circle", category: .social),
        // Video
        Entry(name: "YouTube",   scheme: "youtube://",     symbol: "play.rectangle", category: .video),
        Entry(name: "Netflix",   scheme: "nflx://",        symbol: "film.fill", category: .video),
        Entry(name: "Twitch",    scheme: "twitch://",      symbol: "gamecontroller.fill", category: .video),
        Entry(name: "Disney+",   scheme: "disneyplus://",  symbol: "sparkles.tv", category: .video),
        Entry(name: "Hulu",      scheme: "hulu://",        symbol: "tv", category: .video),
        Entry(name: "Spotify",   scheme: "spotify://",     symbol: "headphones", category: .video),
        // Messaging
        Entry(name: "WhatsApp",  scheme: "whatsapp://",    symbol: "phone.bubble", category: .messaging),
        Entry(name: "Messenger", scheme: "fb-messenger://", symbol: "ellipsis.message.fill", category: .messaging),
        Entry(name: "Telegram",  scheme: "tg://",          symbol: "paperplane.fill", category: .messaging),
        Entry(name: "Discord",   scheme: "discord://",     symbol: "bubble.left.and.bubble.right.fill", category: .messaging),
        Entry(name: "Slack",     scheme: "slack://",       symbol: "number", category: .messaging),
        Entry(name: "iMessage",  scheme: "sms://",         symbol: "message.fill", category: .messaging), // Messages has no app-open scheme; sms:// opens it
        // News & reading
        Entry(name: "Apple News", scheme: "applenews://",  symbol: "newspaper", category: .news),
        Entry(name: "Substack",  scheme: "substack://",    symbol: "envelope.open", category: .news),
        Entry(name: "Medium",    scheme: "medium://",      symbol: "text.justify.left", category: .news),
        // Shopping
        Entry(name: "Amazon",    scheme: "com.amazon.mobile.shopping://", symbol: "cart", category: .shopping),
        Entry(name: "eBay",      scheme: "ebay://",        symbol: "tag", category: .shopping),
        Entry(name: "Temu",      scheme: "temu://",        symbol: "bag", category: .shopping),
        Entry(name: "Shein",     scheme: "shein://",       symbol: "bag.fill", category: .shopping),
        // Dating
        Entry(name: "Tinder",    scheme: "tinder://",      symbol: "flame", category: .dating),
        Entry(name: "Hinge",     scheme: "hinge://",       symbol: "heart", category: .dating),
        Entry(name: "Bumble",    scheme: "bumble://",      symbol: "heart.circle", category: .dating),
    ]

    /// Known apps grouped by category, in category order — for the add-app pickers.
    static var grouped: [(category: Category, entries: [Entry])] {
        Category.allCases.compactMap { cat in
            let entries = known.filter { $0.category == cat }
            return entries.isEmpty ? nil : (cat, entries)
        }
    }

    /// Suggest a known scheme from a typed app name (0031) — the hardest part of
    /// adding a custom app is finding its scheme, so offer one when the name matches.
    static func suggestScheme(forName raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return nil }
        if let exact = known.first(where: { $0.name.lowercased() == name }) { return exact.scheme }
        return known.first(where: { $0.name.lowercased().hasPrefix(name) || name.hasPrefix($0.name.lowercased()) })?.scheme
    }

    /// Normalize user-entered schemes like "myapp" → "myapp://".
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "\(trimmed)://"
    }
}
