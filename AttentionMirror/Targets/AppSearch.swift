import Foundation

/// Catalog search ranking (0061), split out so it can be tested without a view.
///
/// Prefix matches first, then alphabetical. A bare `contains` is the wrong
/// answer for a list people scan by first letter: searching "mess" would put
/// Messenger behind anything that merely contains those letters somewhere, and
/// at ~200 entries that is the difference between finding an app and giving up.
enum AppSearch {
    /// `key` keeps this usable from any row type — the view has its own `Row`,
    /// the tests use plain strings.
    static func rank<T>(_ items: [T], key: (T) -> String, for query: String) -> [T] {
        let q = query.lowercased()
        return items.sorted { a, b in
            let an = key(a), bn = key(b)
            let ap = an.lowercased().hasPrefix(q)
            let bp = bn.lowercased().hasPrefix(q)
            if ap != bp { return ap }
            return an.localizedCaseInsensitiveCompare(bn) == .orderedAscending
        }
    }

    /// Case- and diacritic-insensitive substring match, the filter that runs
    /// before `rank`.
    static func matches(_ name: String, _ query: String) -> Bool {
        name.localizedCaseInsensitiveContains(query)
    }
}
