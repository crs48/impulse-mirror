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

    static let known: [Entry] = [
        Entry(name: "Instagram", scheme: "instagram://", symbol: "camera"),
        Entry(name: "YouTube",   scheme: "youtube://",   symbol: "play.rectangle"),
        Entry(name: "X",         scheme: "twitter://",   symbol: "bird"),
        Entry(name: "TikTok",    scheme: "tiktok://",    symbol: "music.note"),
        Entry(name: "Reddit",    scheme: "reddit://",    symbol: "bubble.left.and.bubble.right"),
        Entry(name: "Facebook",  scheme: "fb://",        symbol: "person.2"),
    ]

    /// Normalize user-entered schemes like "myapp" → "myapp://".
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "\(trimmed)://"
    }
}
