import Foundation

/// What we are willing to send to a model (0038/0040). Aggregates only: every
/// number was computed and verified before it reached the digest, so the model
/// is asked to *phrase* findings, never to derive them. Comparisons arrive
/// pre-formatted ("34 reaches, up from 17 last week") so the model never does
/// arithmetic, not even subtraction.
///
/// In the lab phase (0040) digests come from hand-authored fixtures; in
/// production they will come from a builder over `MirrorStats` + the 0037
/// `InsightEngine`. Versioned because the prompt is written against a shape.
struct WeeklyDigest: Codable, Equatable {
    struct Finding: Codable, Equatable {
        var kind: String       // Insight.Kind.rawValue (0037)
        var sentence: String   // the gated claim, already true
        var n: Int             // evidence behind it
    }

    struct AppWeek: Codable, Equatable {
        var app: String            // display name, not bundle id
        var reaches: Int
        var opens: Int
        /// Pre-formatted week-over-week phrase. Present unless `firstWeek`.
        var comparison: String?
        var topReason: String?     // human words ("bored"), never a key
        var peakHour: Int?         // 0...23
    }

    var version: Int
    var weekEnding: String         // "2026-07-19" — day resolution, deliberately
    var firstWeek: Bool            // true → no priors exist; the model must not compare
    /// Last review's headline, passed back so the model can avoid repeating
    /// itself. The distinctive failure mode of a weekly product (0040).
    var lastHeadline: String?
    var apps: [AppWeek]
    var findings: [Finding]
    var hourHistogram: [Int]       // 24 buckets, all apps

    // 0041 — the two qualitative layers, pre-rendered so fixtures stay
    // hand-authorable. Optional: a digest without them is 0040's payload.
    /// One row per counted reach, mid-table format "Mon | 9:12pm | Instagram
    /// | bored | opened" (DigestDocument adds the outer pipes). Qualitative
    /// tier: the model may observe patterns here, never derive counts.
    var reachLog: [String]?
    /// Selected Q&A transcript blocks ("### Instagram, Tue 11:41pm" + Q:/A:
    /// lines). Sensitive content is excluded before it ever reaches here.
    var reflections: [String]?

    // 0042/0046 — the history layer, pre-rendered like everything else.
    /// Mid-table rows "week of Jul 12 | 43 | 31 | Reddit" for the recent
    /// past (DigestDocument adds the outer pipes). Numeric history is data,
    /// so fixtures may carry it; the consistency test holds saga rows to
    /// their sibling weeks' actual totals.
    var history: [String]?
    /// "What your past reviews said" note lines. NEVER stored in a fixture
    /// (0046): a past review only exists after a generation, so this layer
    /// is injected at run time — by the lab's chained saga run today, by
    /// the StoredReview loop in production later.
    var pastReviews: [String]?
    /// Cross-row claims ("your reaches have risen three weeks in a row"),
    /// pre-verified by whoever built the digest so the model quotes streaks
    /// instead of counting across history rows. Rides inside the Numbers
    /// block, under the same authority as the comparisons.
    var trendNotes: [String]?
}

extension WeeklyDigest {
    var totalReaches: Int { apps.reduce(0) { $0 + $1.reaches } }
    var totalOpens: Int { apps.reduce(0) { $0 + $1.opens } }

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
            add(a.reaches); add(a.opens)
            if let h = a.peakHour {
                add(h)
                let twelve = h % 12
                add(twelve == 0 ? 12 : twelve)   // "22" may be written "10pm"
            }
            out.formUnion((a.comparison ?? "").numerals)
            out.formUnion((a.topReason ?? "").numerals)
        }
        for f in findings { add(f.n); out.formUnion(f.sentence.numerals) }
        hourHistogram.forEach(add)
        add(totalReaches); add(totalOpens); add(apps.count)
        out.formUnion(weekEnding.numerals)
        weekEnding.numerals.compactMap(Int.init).forEach(add)   // "07" also as "7"
        out.formUnion((lastHeadline ?? "").numerals)
        // 0041 — the qualitative layers: times and quoted figures a review may
        // legitimately echo. This widens the allowed set (the lint was always
        // the floor, not the judge); the Grounded axis stays human.
        for row in reachLog ?? [] { out.formUnion(row.numerals) }
        for block in reflections ?? [] { out.formUnion(block.numerals) }
        if let log = reachLog {
            add(log.count)
            add(max(0, log.count - DigestDocument.maxLogRows))   // the "and N more" line
        }
        // 0042/0046 — the history layer: table rows, trend notes and injected
        // past-review notes are all quotable, so their numerals join the set.
        for row in history ?? [] { out.formUnion(row.numerals) }
        for note in trendNotes ?? [] { out.formUnion(note.numerals) }
        for note in pastReviews ?? [] { out.formUnion(note.numerals) }
        return out
    }

    /// The digest with the qualitative layers stripped — what goes inside the
    /// fenced JSON block (0041), so the numbers stay the only numeric source.
    /// Trend notes stay: they are digest-grade quantitative claims (0042).
    var numbersOnly: WeeklyDigest {
        var copy = self
        copy.reachLog = nil
        copy.reflections = nil
        copy.history = nil
        copy.pastReviews = nil
        return copy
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
