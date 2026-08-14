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

    /// The answers eligible to be quoted **verbatim** on the `ownWords` card
    /// (0071): `loggedAnswers` minus anything this app composed out of the
    /// guided drawer's chips. Those sentences are real reasons and they stay
    /// in `reachLog`, where the model should read them; they are just not
    /// prose the user wrote, and a card that puts them in quotation marks is
    /// the app quoting itself.
    ///
    /// It has to be supplied rather than derived. `loggedAnswers` reads the
    /// answers back out of rendered log rows, and a digest has never known
    /// how a reflection was entered — `RealWeekDigest` fills this in from the
    /// reaches themselves.
    ///
    /// Optional with a nil default so every stored fixture and golden decodes
    /// unchanged: nil means "not supplied", which falls back to
    /// `loggedAnswers` and preserves pre-0071 behaviour exactly.
    var quotableAnswers: [String]?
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
        // `quotableAnswers` is a qualitative layer too (0071), and stripping
        // it is not optional. It is a subset of the words already in the log,
        // so leaving it in put every quotable reflection on the wire TWICE —
        // inside the block whose entire contract is that it holds numbers.
        // Fixtures cannot catch this, because every fixture predates the field
        // and encodes it as absent; only a real week has one. The card gate
        // and the quote picker read the digest directly and never see this
        // copy, so nothing downstream misses it.
        copy.quotableAnswers = nil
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

    /// What the `ownWords` card may quote (0071). Falls back to every logged
    /// answer when the field was not supplied, which is every digest written
    /// before this existed and every hand-authored fixture.
    var quotable: [String] { quotableAnswers ?? loggedAnswers }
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
