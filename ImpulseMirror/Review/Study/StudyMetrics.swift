import Foundation

/// The pure metrics layer of the study report (0078 list, revised by 0081;
/// WP3 of 0083). Everything here is computed from a `WeekInstance` alone —
/// no store, no pack files, no model. The renderer and the detectors read
/// these numbers; nothing else invents one.
///
/// Time convention (0083 WP3): fixtures encode `Z` times, and the study is
/// computed in the STUDY'S LOCAL CALENDAR — the fixture times are treated as
/// wall-clock. Concretely: every hour/day extraction below uses a fixed UTC
/// calendar, so "22:42Z" means "10:42 PM on the user's wall clock", never a
/// device-timezone shift. A live caller feeding real reaches must encode
/// wall-clock times the same way.

// MARK: - Taxonomy labels (the ONE label mirror)

extension ClusterID {
    /// Display label, mirrored from `Packs/taxonomy.json` — the single label
    /// lookup in the study layer (`StudyMetricsTests` sync-checks this table
    /// against the file via `#filePath`, the `StudyContractsTests` pattern).
    /// `unclassified` has NO label: it counts toward totals and never enters
    /// a sentence (0078), so a nil here kills any sentence that would have
    /// tried (slot-or-die).
    var label: String? {
        switch self {
        case .gap: return "Filling a gap / a wait"
        case .avoid: return "Avoiding something"
        case .share: return "Wanting to share"
        case .alone: return "Feeling alone"
        case .check: return "Checking on something specific"
        case .blank: return "No reason / autopilot"
        case .status: return "Measuring up"
        case .closeFriends: return "Checking on your people"
        case .create: return "Wanting to make something"
        case .oneMore: return "One more"
        case .learn: return "Learning something"
        case .replies: return "Checking for replies"
        case .validation: return "Seeing who noticed"
        case .intent: return "Meeting someone"
        case .unblock: return "Unblocking work"
        case .stall: return "Stalling"
        case .think: return "Thinking out loud"
        case .company: return "Company"
        case .replyAnxiety: return "Owing a reply"
        case .poke: return "Reaching out first"
        case .triage: return "Clearing the inbox"
        case .inboxIdentity: return "Staying on top of it"
        case .escape: return "Escaping"
        case .oneMoreRun: return "One more run"
        case .unclassified: return nil
        }
    }
}

// MARK: - Hour bands

/// The four hour bands (0078, edge cases pinned by WP0's schema note):
/// morning 5–11, work 11–17, evening 17–22, late 22–02 which SPANS MIDNIGHT
/// (`hour >= 22 || hour < 2`). 02:00–04:59 belongs to NO band and never
/// counts toward a band share.
enum HourBand: String, CaseIterable, Codable, Sendable {
    case morning, work, evening, late

    static func band(forHour hour: Int) -> HourBand? {
        switch hour {
        case 5..<11: return .morning
        case 11..<17: return .work
        case 17..<22: return .evening
        case 22..<24, 0..<2: return .late
        default: return nil          // 02:00–04:59, the deliberate gap
        }
    }

    var startHour: Int {
        switch self {
        case .morning: return 5
        case .work: return 11
        case .evening: return 17
        case .late: return 22
        }
    }

    var endHour: Int {
        switch self {
        case .morning: return 11
        case .work: return 17
        case .evening: return 22
        case .late: return 2
        }
    }

    var startLabel: String { StudyFormat.hourLabel(startHour) }
    var endLabel: String { StudyFormat.hourLabel(endHour) }

    /// The `{band_phrase}` vocabulary for the hour-link sentences.
    var phrase: String {
        switch self {
        case .morning: return "in the morning"
        case .work: return "in the middle of the day"
        case .evening: return "in the evening"
        case .late: return "late at night"
        }
    }
}

// MARK: - Formatting (one place, so goldens cannot drift)

/// Deterministic, locale-independent formatting for every slot value the
/// study layer emits. No `DateFormatter` locales anywhere — the names are
/// fixed tables, so the goldens render identically on any machine.
enum StudyFormat {
    /// The study calendar: fixed UTC, Gregorian (see the file header — the
    /// fixtures' `Z` times are wall-clock by convention).
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday",
                               "Thursday", "Friday", "Saturday"]
    static let weekdayShortNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    static let monthShortNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                  "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// "10 PM", "2 AM", "12 AM" (hour 0), "12 PM" (hour 12).
    static func hourLabel(_ hour: Int) -> String {
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(h12) \(hour < 12 ? "AM" : "PM")"
    }

    /// "Fri 10:42 PM" — the chip-caption timestamp.
    static func timeCaption(_ date: Date) -> String {
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let hour = c.hour ?? 0
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%@ %d:%02d %@",
                      weekdayShortNames[(c.weekday ?? 1) - 1],
                      h12, c.minute ?? 0, hour < 12 ? "AM" : "PM")
    }

    /// Whole-number rounding, half away from zero — every count-ish slot.
    static func int(_ value: Double) -> String { String(Int(value.rounded())) }

    /// Percent as a whole number ("29"), for `{band_pct}` and friends.
    static func percent(_ share: Double) -> String { int(share * 100) }

    /// Ratio to one decimal, trailing ".0" trimmed ("3", "1.4").
    static func ratio(_ value: Double) -> String {
        let tenths = (value * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
    }

    /// "Aug 17-23", or "Aug 28-Sep 3" across a month boundary. ASCII hyphen
    /// on purpose: the report schema's own example uses it, and the en dash's
    /// big sibling is banned outright.
    static func dateRange(startsOn: String, endsOn: String) -> String {
        func parts(_ s: String) -> (month: Int, day: Int)? {
            let p = s.split(separator: "-")
            guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]),
                  (1...12).contains(m) else { return nil }
            return (m, d)
        }
        guard let a = parts(startsOn), let b = parts(endsOn) else {
            return "\(startsOn)-\(endsOn)"
        }
        let am = monthShortNames[a.month - 1], bm = monthShortNames[b.month - 1]
        return a.month == b.month
            ? "\(am) \(a.day)-\(b.day)"
            : "\(am) \(a.day)-\(bm) \(b.day)"
    }
}

// MARK: - Metrics

struct StudyMetrics {
    let week: WeekInstance

    // Totals.
    /// Every reach counts (the fixture week has no `manual` surface — a
    /// `WeekInstance` carries study reaches only).
    let reachesTotal: Int
    /// Reaches with words — the denominator for reasons, quotes, piles.
    let loggedTotal: Int
    /// 0078's skip: an INTERCEPTED reach with no reflection.
    let skipTotal: Int
    /// Everything unrecorded, intercepted or slid-through: `reaches - logged`.
    /// This is the number the report prints ("43 more reaches went
    /// unrecorded") and the share-card's `skip_rate_pct` numerator.
    let unrecordedTotal: Int
    var skipRate: Double {
        reachesTotal == 0 ? 0 : Double(unrecordedTotal) / Double(reachesTotal)
    }

    // Shape of the week.
    /// Index 0 = the study's `starts_on` day. Reaches outside the 7-day
    /// window count toward totals but land in no day/hour bucket.
    let byDay: [Int]
    let byHour: [Int]
    let bandCounts: [HourBand: Int]
    /// Population z-scores over the 7 day counts (σ over n=7, not n-1).
    /// σ = 0 → all zeros: no spike or quiet detector fires on a flat week.
    let dayZScores: [Double]

    /// Half-week trend split (0078 finding 5, declared here and tested):
    /// FIRST HALF = day indices 0–2, SECOND HALF = day indices 4–6, the
    /// middle day (index 3) excluded. Symmetric three-day halves; the same
    /// split serves the reach trend and the reason word-count trend.
    struct HalfWeek: Equatable {
        var firstTotal: Int
        var secondTotal: Int
    }
    let halfWeek: HalfWeek

    /// Reason word-count trend over the same half-week split. `fall` is the
    /// fractional drop from early to late average (0 when early is empty or
    /// zero); the collapsing detector needs `fall >= 0.6` AND at least
    /// `StudyMetrics.trendFloor` logged reflections in EACH half — a floor
    /// this doc declares because 0078 does not (flagged to the lead).
    struct ReasonWordTrend: Equatable {
        var earlyAverage: Double
        var lateAverage: Double
        var earlyCount: Int
        var lateCount: Int
        var fall: Double
    }
    let reasonWords: ReasonWordTrend
    /// Minimum per-half (and per-cluster, for hour links) sample size before
    /// a trend/link claim is allowed. Not in 0078; declared here.
    static let trendFloor = 3

    // Clusters.
    let clusterCounts: [ClusterID: Int]
    /// Share of `loggedTotal` — `unclassified` stays in the denominator
    /// (it counts toward totals) but is never a numerator anyone prints.
    func clusterShare(_ id: ClusterID) -> Double {
        loggedTotal == 0 ? 0 : Double(clusterCounts[id] ?? 0) / Double(loggedTotal)
    }
    struct TopCluster: Equatable {
        var id: ClusterID
        var count: Int
    }
    /// Largest NON-unclassified cluster; ties break by canonical enum order.
    let topCluster: TopCluster?
    /// Distinct non-unclassified clusters with at least one entry.
    let threadCount: Int
    /// Clusters ordered by count desc, ties canonical; unclassified excluded.
    let orderedClusters: [TopCluster]

    // Piles (0081 finding 2 + example code).
    /// Piles that passed the device-side validation: parent is a real
    /// cluster, at least two members are reflections assigned to that
    /// parent, and the name is a VERBATIM fragment (lowercased substring —
    /// the same rule `lab/tools/validate-packs.ts` applies) of a member
    /// reflection. A failing pile dissolves into its parent cluster: it
    /// names nothing and its sort outcome is ignored.
    let validPiles: [WeekInstance.Pile]
    let dissolvedPileIDs: [String]

    // Sort.
    enum Verdict: String, Codable, Equatable {
        case more, less, same
        init(_ v: WeekInstance.SortVerdict) {
            switch v {
            case .more: self = .more
            case .less: self = .less
            case .same: self = .same
            }
        }
    }
    /// The sort outcomes aggregated to clusters (0081: piles are
    /// presentation; doors, compare, and delta run on cluster ids).
    /// Coverage: a pile-id key covers that pile's member count; a bare
    /// cluster-id key covers the cluster's UNPILED remainder (the
    /// pre-grouped tail). A cluster's verdict is the verdict covering the
    /// most of its reflections; ties break less > more > same (a tie leans
    /// toward the user's ask for change — declared here, tested).
    struct SortResolution: Equatable {
        var sortedTotal: Int
        var tallies: [Verdict: Int]
        var clusterVerdicts: [ClusterID: Verdict]
        /// Ordered by the cluster's full count desc, ties canonical.
        var lessClusters: [TopCluster]
        var moreClusters: [TopCluster]
        var sameClusters: [TopCluster]
    }
    let sort: SortResolution?

    // Hour links.
    struct HourLink: Equatable {
        var cluster: ClusterID
        var band: HourBand
        var linkCount: Int
        var clusterTotal: Int
        var share: Double
    }
    /// Qualifying cluster–band links: at least `trendFloor` entries in the
    /// cluster and >= 80% of them in one band (the cluster_hour_link
    /// threshold; the renderer's mirror line and the window-handoff door
    /// read the same list). Strongest first: share desc, then larger
    /// cluster, then canonical order. `unclassified` never links.
    let hourLinks: [HourLink]
    func hourLink(for cluster: ClusterID) -> HourLink? {
        hourLinks.first { $0.cluster == cluster }
    }
    static let hourLinkShare = 0.8

    /// Hour with the most reaches (ties: earliest hour); nil on an empty week.
    let peakHour: Int?
    /// Band with the most reaches (ties: canonical band order); nil when
    /// every reach fell in the 02–05 gap or the week is empty.
    let peakBand: (band: HourBand, count: Int)?

    // Lookups the renderer shares.
    private let reachesByID: [String: WeekInstance.Reach]
    func reach(id: UUID) -> WeekInstance.Reach? {
        reachesByID[id.uuidString.lowercased()]
    }
    func cluster(of reachID: UUID) -> ClusterID? {
        week.clusters?.cluster(for: reachID)
    }
    /// Day-of-week name for a reach date, from the fixed table.
    static func weekdayName(of date: Date, short: Bool = false) -> String {
        let w = StudyFormat.calendar.component(.weekday, from: date) - 1
        return short ? StudyFormat.weekdayShortNames[w] : StudyFormat.weekdayNames[w]
    }

    // MARK: Construction

    init(week: WeekInstance) {
        self.week = week
        let reaches = week.reaches
        let logged = week.loggedReaches
        reachesTotal = reaches.count
        loggedTotal = logged.count
        skipTotal = reaches.filter { $0.intercepted && $0.reflection == nil }.count
        unrecordedTotal = reachesTotal - loggedTotal
        let reachesIndex = Dictionary(uniqueKeysWithValues:
            reaches.map { ($0.id.uuidString.lowercased(), $0) })
        reachesByID = reachesIndex

        // Day/hour buckets, in the study's wall-clock calendar.
        let startDay = Self.parseDay(week.study.startsOn)
        func dayIndex(_ date: Date) -> Int? {
            guard let start = startDay else { return nil }
            let days = StudyFormat.calendar.dateComponents(
                [.day], from: start, to: StudyFormat.calendar.startOfDay(for: date)).day ?? -1
            return (0..<7).contains(days) ? days : nil
        }
        var byDay = [Int](repeating: 0, count: 7)
        var byHour = [Int](repeating: 0, count: 24)
        var bands: [HourBand: Int] = [:]
        for r in reaches {
            if let d = dayIndex(r.at) { byDay[d] += 1 }
            let hour = StudyFormat.calendar.component(.hour, from: r.at)
            byHour[hour] += 1
            if let b = HourBand.band(forHour: hour) { bands[b, default: 0] += 1 }
        }
        self.byDay = byDay
        self.byHour = byHour
        self.bandCounts = bands

        // z-scores: population σ; σ = 0 → all zeros.
        let mean = Double(reachesTotal) / 7
        let variance = byDay.reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) } / 7
        let sigma = variance.squareRoot()
        dayZScores = sigma == 0 ? [Double](repeating: 0, count: 7)
                                : byDay.map { (Double($0) - mean) / sigma }

        // Half-week split: days 0–2 vs 4–6, day 3 excluded (declared above).
        halfWeek = HalfWeek(firstTotal: byDay[0...2].reduce(0, +),
                            secondTotal: byDay[4...6].reduce(0, +))
        func wordCount(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }
        var earlyWords: [Int] = [], lateWords: [Int] = []
        for r in logged {
            guard let d = dayIndex(r.at), let text = r.reflection else { continue }
            if d <= 2 { earlyWords.append(wordCount(text)) }
            if d >= 4 { lateWords.append(wordCount(text)) }
        }
        let earlyAvg = earlyWords.isEmpty ? 0 : Double(earlyWords.reduce(0, +)) / Double(earlyWords.count)
        let lateAvg = lateWords.isEmpty ? 0 : Double(lateWords.reduce(0, +)) / Double(lateWords.count)
        reasonWords = ReasonWordTrend(
            earlyAverage: earlyAvg, lateAverage: lateAvg,
            earlyCount: earlyWords.count, lateCount: lateWords.count,
            fall: earlyAvg == 0 ? 0 : max(0, 1 - lateAvg / earlyAvg))

        // Clusters.
        let assignments = week.clusters?.assignments ?? [:]
        var counts: [ClusterID: Int] = [:]
        for (_, id) in assignments { counts[id, default: 0] += 1 }
        clusterCounts = counts
        let canonicalIndex = { (id: ClusterID) in ClusterID.allCases.firstIndex(of: id)! }
        let ordered = counts
            .filter { $0.key != .unclassified && $0.value > 0 }
            .map { TopCluster(id: $0.key, count: $0.value) }
            .sorted { a, b in
                a.count != b.count ? a.count > b.count
                                   : canonicalIndex(a.id) < canonicalIndex(b.id)
            }
        orderedClusters = ordered
        topCluster = ordered.first
        threadCount = ordered.count

        // Piles: verbatim-validate, dissolve failures (0081 example code).
        var valid: [WeekInstance.Pile] = []
        var dissolved: [String] = []
        for pile in week.piles ?? [] {
            let needle = pile.name.lowercased()
            let members = pile.reflectionIds.compactMap { id -> WeekInstance.Reach? in
                guard let r = reachesIndex[id.uuidString.lowercased()],
                      r.reflection != nil,
                      assignments[id.uuidString.lowercased()] == pile.parentClusterId
                else { return nil }
                return r
            }
            let verbatim = members.contains { $0.reflection?.lowercased().contains(needle) == true }
            if pile.parentClusterId != .unclassified, members.count >= 2, verbatim {
                valid.append(pile)
            } else {
                dissolved.append(pile.id)
            }
        }
        validPiles = valid
        dissolvedPileIDs = dissolved

        // Sort aggregation.
        if let outcomes = week.sort?.outcomes {
            func members(of pile: WeekInstance.Pile) -> Int {
                pile.reflectionIds.filter {
                    assignments[$0.uuidString.lowercased()] == pile.parentClusterId
                }.count
            }
            let pilesByID = Dictionary(uniqueKeysWithValues: valid.map { ($0.id, $0) })
            var piledPerCluster: [ClusterID: Int] = [:]
            for pile in valid { piledPerCluster[pile.parentClusterId, default: 0] += members(of: pile) }

            var sortedTotal = 0
            var tallies: [Verdict: Int] = [:]
            var perCluster: [ClusterID: [Verdict: Int]] = [:]
            for (key, rawVerdict) in outcomes.sorted(by: { $0.key < $1.key }) {
                let verdict = Verdict(rawVerdict)
                let cluster: ClusterID
                let covered: Int
                if let pile = pilesByID[key] {
                    cluster = pile.parentClusterId
                    covered = members(of: pile)
                } else if let bare = ClusterID(rawValue: key), bare != .unclassified {
                    cluster = bare
                    covered = max(0, (counts[bare] ?? 0) - (piledPerCluster[bare] ?? 0))
                } else {
                    continue   // a dissolved pile's outcome, or an unknown key
                }
                sortedTotal += covered
                tallies[verdict, default: 0] += covered
                perCluster[cluster, default: [:]][verdict, default: 0] += covered
            }

            let precedence: [Verdict] = [.less, .more, .same]
            var verdicts: [ClusterID: Verdict] = [:]
            for (cluster, byVerdict) in perCluster {
                verdicts[cluster] = precedence
                    .map { ($0, byVerdict[$0] ?? 0) }
                    .filter { $0.1 > 0 }
                    .max { a, b in
                        a.1 != b.1 ? a.1 < b.1
                                   : precedence.firstIndex(of: a.0)! > precedence.firstIndex(of: b.0)!
                    }?.0
            }
            func clusters(with verdict: Verdict) -> [TopCluster] {
                ordered.filter { verdicts[$0.id] == verdict }
            }
            sort = SortResolution(sortedTotal: sortedTotal,
                                  tallies: tallies,
                                  clusterVerdicts: verdicts,
                                  lessClusters: clusters(with: .less),
                                  moreClusters: clusters(with: .more),
                                  sameClusters: clusters(with: .same))
        } else {
            sort = nil
        }

        // Hour links.
        var links: [HourLink] = []
        for entry in ordered where entry.count >= Self.trendFloor {
            var perBand: [HourBand: Int] = [:]
            for (rid, cid) in assignments where cid == entry.id {
                guard let r = reachesIndex[rid] else { continue }
                let hour = StudyFormat.calendar.component(.hour, from: r.at)
                if let b = HourBand.band(forHour: hour) { perBand[b, default: 0] += 1 }
            }
            guard let best = HourBand.allCases
                .map({ ($0, perBand[$0] ?? 0) })
                .max(by: { $0.1 < $1.1 }), best.1 > 0 else { continue }
            let share = Double(best.1) / Double(entry.count)
            if share >= Self.hourLinkShare {
                links.append(HourLink(cluster: entry.id, band: best.0,
                                      linkCount: best.1, clusterTotal: entry.count,
                                      share: share))
            }
        }
        hourLinks = links.sorted { a, b in
            if a.share != b.share { return a.share > b.share }
            if a.clusterTotal != b.clusterTotal { return a.clusterTotal > b.clusterTotal }
            return canonicalIndex(a.cluster) < canonicalIndex(b.cluster)
        }

        peakHour = byHour.contains(where: { $0 > 0 })
            ? byHour.indices.max(by: { byHour[$0] != byHour[$1] ? byHour[$0] < byHour[$1] : $0 > $1 })
            : nil
        let bestBand = HourBand.allCases
            .map { ($0, bands[$0] ?? 0) }
            .max { $0.1 < $1.1 }
        peakBand = (bestBand?.1 ?? 0) > 0 ? (bestBand!.0, bestBand!.1) : nil
    }

    private static func parseDay(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return StudyFormat.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
}
