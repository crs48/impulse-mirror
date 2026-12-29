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
    /// `key` keeps the single-term callers working; the alias-aware overload
    /// below is what the catalog search uses (0065).
    static func rank<T>(_ items: [T], key: (T) -> String, for query: String) -> [T] {
        rank(items, name: key, aliases: { _ in [] }, for: query)
    }

    /// Rank by name first, then alias, then mere containment (0065).
    ///
    /// **A name match must outrank an alias match**, and that tier is the whole
    /// reason this is not a flat "does any term prefix the query" test. Aliases
    /// are frequently prefixes of *other* apps' names — WhatsApp answers to
    /// "WA", and Walmart, Wayfair and Washington Post all begin with it — so
    /// treating the two equally let an aliased app win a query that another
    /// app's real name answers, purely because it sat earlier in the catalog.
    /// With the tiers, an alias can still find an app nothing else would (X for
    /// "Twitter") but can never displace the app the user actually named.
    ///
    /// Ties break on **input order**, not alphabetically, because the input is
    /// `SchemeRegistry.known` and that list is hand-ordered by prominence.
    /// Alphabetical looks neutral and is worse: once the catalog grew past 33
    /// apps, "insta" started returning *Instacart* above Instagram purely
    /// because a letter sorts earlier, which is not what anybody typing four
    /// letters means.
    static func rank<T>(_ items: [T],
                        name: (T) -> String,
                        aliases: (T) -> [String],
                        for query: String) -> [T] {
        // Decorate once, then sort. `aliases` allocates an array per call, and
        // a comparator runs O(n log n) times: computing the tier inside it cost
        // roughly 3,000 allocations per keystroke at catalog size, in the hot
        // path 0088 spent three passes shrinking.
        let decorated = items.enumerated().map { pair -> (tier: Int, offset: Int, element: T) in
            let tier: Int
            if begins(name(pair.element), query) {
                tier = 0
            } else if aliases(pair.element).contains(where: { begins($0, query) }) {
                tier = 1
            } else {
                tier = 2
            }
            return (tier, pair.offset, pair.element)
        }
        return decorated.sorted {
            $0.tier != $1.tier ? $0.tier < $1.tier : $0.offset < $1.offset
        }.map(\.element)
    }

    /// Case- and diacritic-insensitive substring match, the filter that runs
    /// before `rank`. Diacritics only since 0094, whatever this line said before:
    /// a mirror somebody named "Pokémon" has to turn up for "pokemon".
    static func matches(_ name: String, _ query: String) -> Bool {
        name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive],
                   locale: .current) != nil
    }

    /// The same comparison, at the start of the name only.
    private static func begins(_ name: String, _ query: String) -> Bool {
        name.range(of: query, options: [.anchored, .caseInsensitive, .diacriticInsensitive],
                   locale: .current) != nil
    }

    /// True when the query hits the name or any alias (0065).
    static func matches(name: String, aliases: [String], _ query: String) -> Bool {
        matches(name, query) || aliases.contains { matches($0, query) }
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
        sections(items, name: name, aliases: { _ in [] }, query: query)
    }

    /// As above, but searching also reads `aliases` while **browsing still
    /// reads `name` alone** (0065).
    ///
    /// That split is the important part. Aliases must not reach `indexLetter`
    /// or the alphabetical sort, or "Twitter" would mint a T section and X
    /// would stop living under X — the letter rail is a promise about where
    /// things are, and an app appearing under two letters breaks it.
    static func sections<T>(_ items: [T], name: (T) -> String,
                            aliases: (T) -> [String], query: String)
        -> [(title: String, rows: [T])] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else {
            let hits = items.filter { matches(name: name($0), aliases: aliases($0), trimmed) }
            return hits.isEmpty ? []
                                : [("Results", rank(hits, name: name, aliases: aliases, for: trimmed))]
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
    /// that does not start with one (8 Ball Pool, 9GAG). An accented Latin letter
    /// goes under the plain one, or "Été" would sit alone after Z (0094). Any
    /// other script keeps its own letters.
    static func indexLetter(_ name: String) -> String {
        guard let first = name.first, first.isLetter else { return "#" }
        let plain = String(first).folding(options: .diacriticInsensitive, locale: nil)
        return (plain.allSatisfy(\.isASCII) ? plain : String(first)).uppercased()
    }
}
