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
    ///
    /// Ties break on **input order**, not alphabetically, because the input is
    /// `SchemeRegistry.known` and that list is hand-ordered by prominence
    /// within each category. Alphabetical looks neutral and is worse: once the
    /// catalog grew past 33 apps, "insta" started returning *Instacart* above
    /// Instagram purely because a letter sorts earlier, which is not what
    /// anybody typing four letters means.
    static func rank<T>(_ items: [T], key: (T) -> String, for query: String) -> [T] {
        let q = query.lowercased()
        return items.enumerated().sorted { a, b in
            let ap = key(a.element).lowercased().hasPrefix(q)
            let bp = key(b.element).lowercased().hasPrefix(q)
            if ap != bp { return ap }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Case- and diacritic-insensitive substring match, the filter that runs
    /// before `rank`.
    static func matches(_ name: String, _ query: String) -> Bool {
        name.localizedCaseInsensitiveContains(query)
    }

    /// The add screen's sections, as pure data (0061).
    ///
    /// Lives here rather than in the view so it can be tested: the view needs
    /// SwiftData, which is why its grouping went uncovered long enough for
    /// "search finds nothing" to be a plausible bug report rather than an
    /// immediately answerable question.
    ///
    /// - A non-empty query collapses everything to one ranked "Results" list.
    /// - An empty query pins tracked apps to the top, then lists each
    ///   category's *untracked* apps, so no app appears twice.
    static func sections<T>(_ items: [T],
                            name: (T) -> String,
                            isTracked: (T) -> Bool,
                            category: (T) -> String?,
                            categoryOrder: [String],
                            query: String) -> [(title: String, rows: [T])] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else {
            let hits = items.filter { matches(name($0), trimmed) }
            return hits.isEmpty ? [] : [("Results", rank(hits, key: name, for: trimmed))]
        }

        var out: [(String, [T])] = []
        let tracked = items.filter(isTracked)
        if !tracked.isEmpty { out.append(("Tracked", tracked)) }
        for title in categoryOrder {
            let rows = items.filter { category($0) == title && !isTracked($0) }
            if !rows.isEmpty { out.append((title, rows)) }
        }
        let orphans = items.filter { category($0) == nil && !isTracked($0) }
        if !orphans.isEmpty { out.append(("Your own", orphans)) }
        return out
    }
}
