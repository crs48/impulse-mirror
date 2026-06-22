import Foundation

/// Built-in URL schemes for common target apps, used to deep-link the user
/// back after they choose to proceed (0001). Users can also enter a custom
/// scheme when adding a target.
enum SchemeRegistry {
    struct Entry: Identifiable, Hashable {
        var id: String { scheme }
        let name: String
        let scheme: String
        let symbol: String
    }

    /// Well-known custom URL schemes for common apps, used to deep-link the user
    /// back after they choose to proceed (0001). These aren't published by Apple
    /// and can drift between app versions — `openURL` just no-ops if a scheme is
    /// wrong, so they're worth re-verifying occasionally. Apps not listed here can
    /// still be added with a custom or empty scheme (0016).
    static let known: [Entry] = [
        Entry(name: "Instagram", scheme: "instagram://",   symbol: "camera"),
        Entry(name: "YouTube",   scheme: "youtube://",     symbol: "play.rectangle"),
        Entry(name: "X",         scheme: "twitter://",     symbol: "bird"),
        Entry(name: "TikTok",    scheme: "tiktok://",      symbol: "music.note"),
        Entry(name: "Reddit",    scheme: "reddit://",      symbol: "bubble.left.and.bubble.right"),
        Entry(name: "Facebook",  scheme: "fb://",          symbol: "person.2"),
        Entry(name: "Threads",   scheme: "barcelona://",   symbol: "at"),                              // Threads' real internal scheme
        Entry(name: "Snapchat",  scheme: "snapchat://",    symbol: "camera.fill"),
        Entry(name: "Pinterest", scheme: "pinterest://",   symbol: "pin.fill"),
        Entry(name: "LinkedIn",  scheme: "linkedin://",    symbol: "briefcase.fill"),
        Entry(name: "Twitch",    scheme: "twitch://",      symbol: "gamecontroller.fill"),
        Entry(name: "Netflix",   scheme: "nflx://",        symbol: "film.fill"),
        Entry(name: "Spotify",   scheme: "spotify://",     symbol: "headphones"),
        Entry(name: "Tumblr",    scheme: "tumblr://",      symbol: "text.bubble.fill"),
        Entry(name: "WhatsApp",  scheme: "whatsapp://",    symbol: "phone.bubble"),
        Entry(name: "Messenger", scheme: "fb-messenger://", symbol: "ellipsis.message.fill"),
        Entry(name: "Telegram",  scheme: "tg://",          symbol: "paperplane.fill"),
        Entry(name: "Discord",   scheme: "discord://",     symbol: "bubble.left.and.bubble.right.fill"),
        Entry(name: "Slack",     scheme: "slack://",       symbol: "number"),
        Entry(name: "iMessage",  scheme: "sms://",         symbol: "message.fill"),                    // Messages has no app-open scheme; sms:// opens it
    ]

    /// Normalize user-entered schemes like "myapp" → "myapp://".
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "\(trimmed)://"
    }
}
