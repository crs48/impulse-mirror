import Foundation

/// What we are willing to send to a model (0038/0040). Aggregates only: every
/// number was computed and verified before it reached the digest, so the model
/// is asked to *phrase* findings, never to derive them. Comparisons arrive
/// pre-formatted ("34 reaches, up from 17 last week") so the model never does
/// arithmetic, not even subtraction.
///
/// Built by `RealWeekDigest` from this device's reaches, in both production and
/// the lab — the fixtures are recordings of that same shape (0055). Everything
/// here is a count, a pre-formatted comparison, or the user's own words.
struct WeeklyDigest: Codable, Equatable {
    struct AppWeek: Codable, Equatable {
        var app: String            // display name, not bundle id
        var reaches: Int
        /// Pre-formatted week-over-week phrase. Present unless `firstWeek`.
        var comparison: String?
        var peakHour: Int?         // 0...23
    }

    var weekEnding: String         // "2026-07-19" — day resolution, deliberately
    var firstWeek: Bool            // true → no priors exist; the model must not compare
    /// Last review's headline, passed back so the model can avoid repeating
    /// itself. The distinctive failure mode of a weekly product (0040).
    var lastHeadline: String?
    var apps: [AppWeek]
    var hourHistogram: [Int]       // 24 buckets, all apps

    // 0041 — the two qualitative layers, pre-rendered so fixtures stay
    // hand-authorable. Optional: a digest without them is 0040's payload.
    /// One row per counted reach, mid-table format "Mon | 9:12pm | Instagram
    /// | bored" (DigestDocument adds the outer pipes). Qualitative
    /// tier: the model may observe patterns here, never derive counts.
    var reachLog: [String]?
}

extension WeeklyDigest {
    var totalReaches: Int { apps.reduce(0) { $0 + $1.reaches } }

    /// The evidence floor (0038): a week thinner than this has nothing to say,
    /// and fluent prose would hide that far better than a chart would.
    static let evidenceFloor = 10
    var meetsEvidenceFloor: Bool { totalReaches >= Self.evidenceFloor }

    /// Every numeral a generated review is allowed to contain (0040). The lint
    /// rejects any numeral outside this set — the mechanical half of Grounded.
    /// Generous on inclusion (12-hour conversions of peak hours, date parts,
    /// the totals the template itself quotes), strict on everything else: a
    /// correctly quoted total passes, an invented or miscomputed one is caught.
    var allNumerals: Set<String> {
        var out = Set<String>()
        func add(_ n: Int) { out.insert(String(n)) }
        for a in apps {
            add(a.reaches)
            if let h = a.peakHour {
                add(h)
                let twelve = h % 12
                add(twelve == 0 ? 12 : twelve)   // "22" may be written "10pm"
            }
            out.formUnion((a.comparison ?? "").numerals)
        }
        hourHistogram.forEach(add)
        // The clock card's hour, in both 24- and 12-hour forms: the card
        // renders it and the template quotes it, so it is quotable evidence.
        if let peak = CardComposer.dominantHour(hourHistogram) {
            add(peak)
            let twelve = peak % 12
            add(twelve == 0 ? 12 : twelve)
        }
        add(totalReaches); add(apps.count)
        out.formUnion(weekEnding.numerals)
        weekEnding.numerals.compactMap(Int.init).forEach(add)   // "07" also as "7"
        out.formUnion((lastHeadline ?? "").numerals)
        // 0041 — the qualitative layers: times and quoted figures a review may
        // legitimately echo. This widens the allowed set (the lint was always
        // the floor, not the judge); the Grounded axis stays human.
        for row in reachLog ?? [] { out.formUnion(row.numerals) }
        if let log = reachLog {
            add(log.count)
            add(max(0, log.count - DigestDocument.maxLogRows))   // the "and N more" line
        }
        return out
    }

    /// The digest with the qualitative layers stripped — what goes inside the
    /// fenced JSON block (0041), so the numbers stay the only numeric source.
    var numbersOnly: WeeklyDigest {
        var copy = self
        copy.reachLog = nil
        return copy
    }
}

extension WeeklyDigest {
    /// The user's answers, in the order they were given — read back out of the
    /// log, which is where they live (0055). A reach with no reflection is a
    /// skip and contributes nothing here.
    var loggedAnswers: [String] {
        (reachLog ?? []).compactMap { row in
            let cols = row.components(separatedBy: " | ")
            guard cols.count == 4, cols[3] != "no reason given" else { return nil }
            return cols[3]
        }
    }
}

extension String {
    /// Maximal digit runs, e.g. "34 reaches, up from 17" → ["34", "17"].
    var numerals: [String] {
        var runs: [String] = []
        var current = ""
        for ch in self {
            if ch.isNumber { current.append(ch) }
            else if !current.isEmpty { runs.append(current); current = "" }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }
}
