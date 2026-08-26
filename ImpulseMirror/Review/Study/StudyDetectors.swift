import Foundation

/// The six anomaly detectors (0078's table, gate D2: no turnback detector,
/// deliberately). Pure predicates over `StudyMetrics` — no model, no store.
/// Each firing produces two ready-to-fill sentences: the report's
/// observation (`anomalies.observed.*`) and the closing question
/// (`question.*`), both as template ids + slot values so the renderer and
/// the closing UI never compose a word themselves.
///
/// Thresholds (0078, frozen):
///   spike_day            day z >= 1.5
///   quiet_day            day z <= -1.5
///   late_night           late-band share >= 0.35 of all reaches
///   cluster_dominates    top cluster share >= 0.4 of logged
///   reasons_collapsing   word-count fall >= 60% (early half vs late half)
///   cluster_hour_link    >= 80% of a cluster's entries in one band
///
/// Floors this file declares because 0078 does not (flagged in the WP3
/// report): reasons_collapsing needs >= `StudyMetrics.trendFloor` logged
/// reflections in EACH half; cluster_hour_link needs a cluster of at least
/// `StudyMetrics.trendFloor` entries. Without them a single three-word
/// reflection could fire a trend claim.
///
/// curiosity_rank (declared here, tested): findings order by STRENGTH —
/// how far past its threshold the detector fired, as `value / threshold` —
/// descending, ties broken by the canonical `DetectorID` order. The top 2
/// become closing questions; the top 4 (after the renderer's mirror-line
/// dedupe) become the report's observations.

/// A template reference plus the values that fill it. The renderer turns
/// this into a block via `StudyTemplates.fill` (slot-or-die applies there).
struct SlotFill: Equatable {
    var templateID: String
    var slots: [String: String]
}

struct DetectorFinding: Equatable {
    var id: WeekInstance.DetectorID
    /// value / threshold — 1.0 is a bare firing; bigger is more curious.
    var strength: Double
    var observation: SlotFill
    var question: SlotFill
}

enum StudyDetectors {
    static let spikeZ = 1.5
    static let quietZ = -1.5
    static let lateNightShare = 0.35
    static let dominanceShare = 0.4
    static let collapseFall = 0.6

    /// All fired detectors, curiosity-ranked (strongest first). At most one
    /// finding per detector: spike/quiet pick the most extreme day,
    /// cluster_hour_link the strongest qualifying cluster.
    static func findings(from m: StudyMetrics) -> [DetectorFinding] {
        var out: [DetectorFinding] = []

        func dayName(_ index: Int) -> String? {
            // The weekday of starts_on + index, via the by-day bucket
            // convention (index 0 == starts_on).
            let parts = m.week.study.startsOn.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let start = StudyFormat.calendar.date(from: DateComponents(
                      year: parts[0], month: parts[1], day: parts[2])),
                  let day = StudyFormat.calendar.date(byAdding: .day, value: index, to: start)
            else { return nil }
            return StudyMetrics.weekdayName(of: day)
        }

        // spike_day / quiet_day. "Every other day averaged {avg}".
        func dayFinding(_ id: WeekInstance.DetectorID, index: Int, z: Double) -> DetectorFinding? {
            guard let weekday = dayName(index) else { return nil }
            let count = m.byDay[index]
            let othersAvg = Double(m.reachesTotal - count) / 6
            let slots = ["weekday": weekday,
                         "count": String(count),
                         "avg": StudyFormat.int(othersAvg)]
            let question: SlotFill
            switch id {
            case .spikeDay:
                question = SlotFill(templateID: "question.spike_day",
                                    slots: ["weekday": weekday,
                                            "ratio": StudyFormat.ratio(
                                                othersAvg == 0 ? 0 : Double(count) / othersAvg)])
            default:
                question = SlotFill(templateID: "question.quiet_day", slots: slots)
            }
            return DetectorFinding(
                id: id,
                strength: abs(z) / spikeZ,
                observation: SlotFill(templateID: "anomalies.observed.\(id.rawValue)", slots: slots),
                question: question)
        }
        if let maxIdx = m.dayZScores.indices.max(by: { a, b in
            m.dayZScores[a] != m.dayZScores[b] ? m.dayZScores[a] < m.dayZScores[b] : a > b
        }), m.dayZScores[maxIdx] >= spikeZ,
           let f = dayFinding(.spikeDay, index: maxIdx, z: m.dayZScores[maxIdx]) {
            out.append(f)
        }
        if let minIdx = m.dayZScores.indices.min(by: { a, b in
            m.dayZScores[a] != m.dayZScores[b] ? m.dayZScores[a] < m.dayZScores[b] : a < b
        }), m.dayZScores[minIdx] <= quietZ,
           let f = dayFinding(.quietDay, index: minIdx, z: m.dayZScores[minIdx]) {
            out.append(f)
        }

        // late_night.
        if m.reachesTotal > 0 {
            let share = Double(m.bandCounts[.late] ?? 0) / Double(m.reachesTotal)
            if share >= lateNightShare {
                let slots = ["band_pct": StudyFormat.percent(share),
                             "late_start": HourBand.late.startLabel]
                out.append(DetectorFinding(
                    id: .lateNight,
                    strength: share / lateNightShare,
                    observation: SlotFill(templateID: "anomalies.observed.late_night", slots: slots),
                    question: SlotFill(templateID: "question.late_night", slots: slots)))
            }
        }

        // cluster_dominates.
        if let top = m.topCluster, let label = top.id.label, m.loggedTotal > 0 {
            let share = Double(top.count) / Double(m.loggedTotal)
            if share >= dominanceShare {
                out.append(DetectorFinding(
                    id: .clusterDominates,
                    strength: share / dominanceShare,
                    observation: SlotFill(
                        templateID: "anomalies.observed.cluster_dominates",
                        slots: ["cluster_label": label,
                                "cluster_count": String(top.count),
                                "logged_total": String(m.loggedTotal)]),
                    question: SlotFill(templateID: "question.cluster_dominates",
                                       slots: ["cluster_label": label])))
            }
        }

        // reasons_collapsing.
        let trend = m.reasonWords
        if trend.earlyCount >= StudyMetrics.trendFloor,
           trend.lateCount >= StudyMetrics.trendFloor,
           trend.fall >= collapseFall {
            out.append(DetectorFinding(
                id: .reasonsCollapsing,
                strength: trend.fall / collapseFall,
                observation: SlotFill(
                    templateID: "anomalies.observed.reasons_collapsing",
                    slots: ["early_words": StudyFormat.int(trend.earlyAverage),
                            "late_words": StudyFormat.int(trend.lateAverage)]),
                question: SlotFill(templateID: "question.reasons_collapsing", slots: [:])))
        }

        // cluster_hour_link — the strongest qualifying link only.
        if let link = m.hourLinks.first, let label = link.cluster.label {
            out.append(DetectorFinding(
                id: .clusterHourLink,
                strength: link.share / StudyMetrics.hourLinkShare,
                observation: SlotFill(
                    templateID: "anomalies.observed.cluster_hour_link",
                    slots: ["link_count": String(link.linkCount),
                            "cluster_total": String(link.clusterTotal),
                            "cluster_label": label,
                            "band_phrase": link.band.phrase]),
                question: SlotFill(
                    templateID: "question.cluster_hour_link",
                    slots: ["cluster_label": label,
                            "band_phrase": link.band.phrase])))
        }

        // curiosity_rank.
        let order = WeekInstance.DetectorID.allCases
        return out.sorted { a, b in
            a.strength != b.strength
                ? a.strength > b.strength
                : order.firstIndex(of: a.id)! < order.firstIndex(of: b.id)!
        }
    }

    /// The closing asks the top TWO questions (0083 WP3 brief; the schema's
    /// answer cap of 3 is an upper bound, not a target).
    static func closingQuestions(_ findings: [DetectorFinding]) -> [DetectorFinding] {
        Array(findings.prefix(2))
    }

    /// The report's anomalies section may list up to FOUR observations
    /// (0081 finding 1). The renderer dedupes against its mirror line
    /// before applying this cap.
    static func observations(_ findings: [DetectorFinding]) -> [DetectorFinding] {
        Array(findings.prefix(4))
    }
}
