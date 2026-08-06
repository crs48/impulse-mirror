import Foundation

/// Does a name the *user* typed refer to an app we already know about? (0065)
///
/// Written once because three callers want exactly this comparison and any
/// disagreement between them would be a bug you could only find on a device:
///
/// 1. The request sheet, deciding whether to say "already in the app as X".
/// 2. The request sheet, deciding whether to say "on our wishlist too".
/// 3. The arrival notice, deciding whether an app somebody asked for has since
///    joined the catalog.
///
/// Deliberately blunt. It folds case, strips everything that is not a letter or
/// a digit, and compares for equality — so "Disney +", "disney+" and "DISNEY+"
/// all land on Disney+, while "insta" does **not** match Instagram. Substring
/// matching belongs in `AppSearch`, where a partial query is the whole point;
/// here a loose match would mean telling somebody their request was already
/// handled when it was not, which is worse than answering blankly.
enum AppNameMatch {
    /// Case-folded, punctuation- and space-stripped. `nil` for a name that has
    /// no alphanumerics at all, which cannot match anything.
    static func normalize(_ raw: String) -> String? {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                 locale: .current)
        let stripped = folded.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
        return stripped.isEmpty ? nil : stripped
    }

    /// True when `typed` names this app, by its display name or any alias.
    static func names(_ typed: String, name: String, aliases: [String]) -> Bool {
        guard let needle = normalize(typed) else { return false }
        return ([name] + aliases).contains { normalize($0) == needle }
    }

    /// The catalog entry a typed name refers to, if any.
    static func entry(for typed: String,
                      in catalog: [SchemeRegistry.Entry] = SchemeRegistry.known)
        -> SchemeRegistry.Entry? {
        catalog.first { names(typed, name: $0.name, aliases: $0.aliases) }
    }

    /// The wishlist entry a typed name refers to, if any.
    static func wish(for typed: String,
                     in wishlist: [SchemeRegistry.Wish] = SchemeRegistry.wishlist)
        -> SchemeRegistry.Wish? {
        wishlist.first { names(typed, name: $0.name, aliases: $0.aliases) }
    }
}
