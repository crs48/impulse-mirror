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
    /// `key` keeps the single-term callers working; `terms` is what searching
    /// actually reads (0065) — the display name **plus** any aliases.
    static func rank<T>(_ items: [T], key: (T) -> String, for query: String) -> [T] {
        rank(items, terms: { [key($0)] }, for: query)
    }

    /// A prefix hit on an *alias* ranks like a prefix hit on the name (0065),
    /// which is the whole point: "twit" has to put X first, not bury it under
    /// everything merely containing those letters.
    static func rank<T>(_ items: [T], terms: (T) -> [String], for query: String) -> [T] {
        let q = query.lowercased()
        func prefixes(_ item: T) -> Bool {
            terms(item).contains { $0.lowercased().hasPrefix(q) }
        }
        return items.enumerated().sorted { a, b in
            let ap = prefixes(a.element)
            let bp = prefixes(b.element)
            if ap != bp { return ap }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Case- and diacritic-insensitive substring match, the filter that runs
    /// before `rank`.
    static func matches(_ name: String, _ query: String) -> Bool {
        name.localizedCaseInsensitiveContains(query)
    }

    /// True when the query hits the name or any alias (0065).
    static func matches(terms: [String], _ query: String) -> Bool {
        terms.contains { matches($0, query) }
    }

    /// Which alias a query matched, if it matched an alias rather than the
    /// name. The row shows it, so an alias hit is legible: searching "Twitter"
    /// and getting a row called "X" is only reassuring if the row says why.
    static func matchedAlias(name: String, aliases: [String], query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !matches(name, trimmed) else { return nil }
        return aliases.first { matches($0, trimmed) }
    }

    /// The add screen's sections, as pure data (0061).
    ///
    /// Lives here rather than in the view so it can be tested: the view needs
    /// SwiftData, which is why its grouping went uncovered long enough for
    /// "search finds nothing" to be a plausible bug report rather than an
    /// immediately answerable question.
    ///
    /// Browsing is **alphabetical**, not by category (2026-08-04), matching
    /// the App Library: at 220 apps the question is "where is the app I have
    /// in mind", and a name is what somebody has in mind. Categories still
    /// exist and still matter — they are what the corpus buckets on — they
    /// are just not how this list is read.
    ///
    /// A non-empty query collapses everything to one ranked "Results" list.
    static func sections<T>(_ items: [T], name: (T) -> String, query: String)
        -> [(title: String, rows: [T])] {
        sections(items, name: name, terms: { [name($0)] }, query: query)
    }

    /// As above, but searching reads `terms` (name plus aliases) while
    /// **browsing still reads `name` alone** (0065).
    ///
    /// That split is the important part. Aliases must not reach `indexLetter`
    /// or the alphabetical sort, or "Twitter" would mint a T section and X
    /// would stop living under X — the letter rail is a promise about where
    /// things are, and an app appearing under two letters breaks it.
    static func sections<T>(_ items: [T], name: (T) -> String, terms: (T) -> [String], query: String)
        -> [(title: String, rows: [T])] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else {
            let hits = items.filter { matches(terms: terms($0), trimmed) }
            return hits.isEmpty ? [] : [("Results", rank(hits, terms: terms, for: trimmed))]
        }
        let sorted = items.sorted {
            name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending
        }
        return Dictionary(grouping: sorted, by: { indexLetter(name($0)) })
            .sorted { lhs, rhs in
                // "#" sorts last, the way the App Library puts it after Z.
                if lhs.key == "#" { return false }
                if rhs.key == "#" { return true }
                return lhs.key < rhs.key
            }
            .map { ($0.key, $0.value) }
    }

    /// The section a name belongs to: its first letter, or "#" for anything
    /// that does not start with one (8 Ball Pool, 9GAG).
    static func indexLetter(_ name: String) -> String {
        guard let first = name.first, first.isLetter else { return "#" }
        return String(first).uppercased()
    }
}
