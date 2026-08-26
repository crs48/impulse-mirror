import Foundation

/// WeekInstance → StudyReport (0078's skeleton as revised by 0081's mapping
/// table; gates D2/D3 baked in). Pure: fixtures in, document out — the view
/// (WP7) renders the document and adds nothing.
///
/// The invariants this file owns:
///  - Every `SectionKey.canonicalOrder` key appears EXACTLY once, in order,
///    with a `hidden` flag. Two weeks therefore diff to slot values and
///    hidden flags (0078's diff invariant).
///  - Every sentence is a `templates.json` fill; an unfilled slot kills the
///    sentence (`StudyTemplates.fill` returns nil, the block is omitted).
///  - `unclassified` never enters a sentence, a caption, or a thread row.
///  - Hidden sections carry no content; the meta `hidden_note` line counts
///    them.
///
/// Hidden rules (0083 WP3, the brief's list, interpreted where it is
/// silent — interpretations flagged in the WP3 report):
///  - rhythm hides below 40 reaches.
///  - sort_summary, doors, and full_record need a sort. (full_record as a
///    sort-gated section is an interpretation: the record renders grouped
///    with verdicts, and the brief's sparse expectation hides it.)
///  - answers_echo needs a baseline (and a top cluster to lean on).
///  - anomalies needs answered closing questions.
///  - quotes and share_card need the user's pick (`share_card_quote_id`,
///    gate D3 — "picks" in the brief). The desk's unpicked top list alone
///    does not surface a quotes section.
///  - intention needs a closing intention.
///  - delta is a stub, hidden in v1 (week 2+ material); archive is the
///    on-device stub, hidden.
enum StudyRenderer {

    static let rhythmFloor = 40

    /// `sharperQuestions` (0083 Wave 1 retro, threaded by WP5): the resolved
    /// pack's per-cluster wording for the `doors.sharper_question` template's
    /// `{sharper}` slot — the pack, not a model, supplies it. Defaults to
    /// empty, under which the door is omitted exactly as before (slot-or-die),
    /// so the committed goldens render byte-identically.
    static func render(week: WeekInstance, templates: StudyTemplates,
                       sharperQuestions: [ClusterID: String] = [:]) -> StudyReport {
        let m = StudyMetrics(week: week)
        let findings = StudyDetectors.findings(from: m)
        let app = week.study.appName

        // The user's share-card pick (gate D3): must resolve to a quotable
        // member of quotes.top — never generated, never curated.
        let sharePick: WeekInstance.Reach? = {
            guard let pick = week.closing?.shareCardQuoteId,
                  week.quotes?.top?.contains(pick) == true,
                  let reach = m.reach(id: pick),
                  reach.reflection != nil,
                  reach.inputMethod != "buttons"
            else { return nil }
            return reach
        }()

        // Quote chips: the desk's ranked top picks, buttons-method excluded
        // (0071's quotableAnswers rule).
        let topQuoteReaches: [WeekInstance.Reach] = (week.quotes?.top ?? []).compactMap {
            guard let reach = m.reach(id: $0), reach.reflection != nil,
                  reach.inputMethod != "buttons" else { return nil }
            return reach
        }

        var sections: [StudyReport.Section] = []
        for key in SectionKey.canonicalOrder {
            sections.append(section(key, week: week, metrics: m, findings: findings,
                                    templates: templates, app: app,
                                    sharePick: sharePick, topQuotes: topQuoteReaches,
                                    sharperQuestions: sharperQuestions))
        }

        let hiddenCount = sections.filter(\.hidden).count
        let hiddenNote = hiddenCount > 0
            ? templates.fill("hidden.note", ["hidden_count": String(hiddenCount)])?.text
            : nil

        return StudyReport(
            schema: 1,
            meta: StudyReport.Meta(
                packID: week.study.packId,
                appName: app,
                weekIndex: week.study.weekIndex,
                dateRange: StudyFormat.dateRange(startsOn: week.study.startsOn,
                                                 endsOn: week.study.endsOn),
                startsOn: week.study.startsOn,
                hiddenNote: hiddenNote),
            sections: sections)
    }

    // MARK: - Sections

    private static func section(
        _ key: SectionKey, week: WeekInstance, metrics m: StudyMetrics,
        findings: [DetectorFinding], templates t: StudyTemplates, app: String,
        sharePick: WeekInstance.Reach?, topQuotes: [WeekInstance.Reach],
        sharperQuestions: [ClusterID: String]
    ) -> StudyReport.Section {
        func hidden() -> StudyReport.Section {
            StudyReport.Section(key: key, hidden: true, blocks: nil, chips: nil, data: nil)
        }
        func visible(_ blocks: [StudyReport.Block?], chips: [StudyReport.Chip]? = nil,
                     data: JSONValue? = nil) -> StudyReport.Section {
            StudyReport.Section(key: key, hidden: false,
                                blocks: blocks.compactMap { $0 },
                                chips: chips, data: data)
        }

        switch key {
        case .header:
            return visible([
                t.fill("header.summary", ["app": app,
                                          "reaches_total": String(m.reachesTotal),
                                          "logged_total": String(m.loggedTotal)]),
                t.fill("header.frame", [:]),
            ])

        case .sortSummary:
            guard let sort = m.sort else { return hidden() }
            let less = sort.tallies[.less] ?? 0
            var blocks = [t.fill("sort_summary.headline",
                                 ["sorted_total": String(sort.sortedTotal)])]
            if less > 0 {
                // "You asked for less of 0 of your…" is not a sentence
                // anyone should read; the reading line renders only when
                // something was asked for less.
                blocks.append(t.fill("sort_summary.reading",
                                     ["less_count": String(less),
                                      "sorted_total": String(sort.sortedTotal)]))
            }
            return visible(blocks, data: .object([
                "sort_tallies": .object([
                    "more": .int(sort.tallies[.more] ?? 0),
                    "same": .int(sort.tallies[.same] ?? 0),
                    "less": .int(less),
                ]),
            ]))

        case .counts:
            // The callout names the most extreme day when one clears the
            // detector bar (|z| >= 1.5, ties to the earlier day); otherwise
            // the week reads steady.
            let dailyAvg = StudyFormat.int(Double(m.reachesTotal) / 7)
            let outlier = m.dayZScores.indices
                .filter { abs(m.dayZScores[$0]) >= StudyDetectors.spikeZ }
                .max { a, b in
                    abs(m.dayZScores[a]) != abs(m.dayZScores[b])
                        ? abs(m.dayZScores[a]) < abs(m.dayZScores[b])
                        : a > b
                }
            let callout: StudyReport.Block?
            if let outlier, let weekday = weekdayName(of: outlier, week: week) {
                callout = t.fill("counts.callout",
                                 ["daily_avg": dailyAvg,
                                  "outlier_weekday": weekday,
                                  "outlier_count": String(m.byDay[outlier])])
            } else {
                callout = t.fill("counts.callout_flat", ["daily_avg": dailyAvg])
            }
            return visible([callout],
                           data: .object(["by_day": .array(m.byDay.map { .int($0) })]))

        case .rhythm:
            guard m.reachesTotal >= rhythmFloor else { return hidden() }
            // The sentence reports the PEAK band (the design's late-share
            // line generalized: the band that actually carried the week).
            var blocks: [StudyReport.Block?] = []
            if let peak = m.peakBand {
                blocks.append(t.fill("rhythm.band_share", [
                    "band_count": String(peak.count),
                    "band_pct": StudyFormat.percent(Double(peak.count) / Double(m.reachesTotal)),
                    "band_start": peak.band.startLabel,
                    "band_end": peak.band.endLabel,
                ]))
            }
            return visible(blocks,
                           data: .object(["by_hour": .array(m.byHour.map { .int($0) })]))

        case .reasons:
            var blocks = [
                t.fill("reasons.headline", ["logged_total": String(m.loggedTotal),
                                            "thread_count": String(m.threadCount)]),
                t.fill("reasons.provenance", [:]),
            ]
            if m.unrecordedTotal > 0 {
                blocks.append(t.fill("reasons.skips",
                                     ["skip_count": String(m.unrecordedTotal)]))
            }
            let threads: [JSONValue] = m.orderedClusters.map { entry in
                var row: [String: JSONValue] = [
                    "cluster_id": .string(entry.id.rawValue),
                    "label": .string(entry.id.label ?? ""),
                    "count": .int(entry.count),
                ]
                if let verdict = m.sort?.clusterVerdicts[entry.id] {
                    row["verdict"] = .string(verdict.rawValue)
                }
                return .object(row)
            }
            return visible(blocks, data: .object(["threads": .array(threads)]))

        case .quotes:
            guard sharePick != nil, !topQuotes.isEmpty else { return hidden() }
            let chips = topQuotes.map { chip(for: $0, metrics: m) }
            return visible([
                t.fill("quotes.headline", ["quote_count": String(chips.count)]),
                t.fill("quotes.provenance", [:]),
            ], chips: chips)

        case .answersEcho:
            guard let baseline = baselineHopeAnswer(week),
                  let topLabel = m.topCluster?.id.label
            else { return hidden() }
            return visible([
                t.fill("answers_echo.tension", ["baseline_quote": baseline.text,
                                                "top_cluster_label": topLabel]),
            ])

        case .anomalies:
            guard let answers = week.closing?.anomalyAnswers, !answers.isEmpty
            else { return hidden() }
            // The mirror line: the strongest cluster-hour link, else the
            // largest cluster (the brief's stated preference). Whichever
            // detector the mirror line voices is dropped from the observed
            // list so the section never says the same thing twice.
            var blocks: [StudyReport.Block?] = []
            var voicedByMirror: WeekInstance.DetectorID?
            if let link = m.hourLinks.first, let label = link.cluster.label {
                blocks.append(t.fill("mirror_line.hour_link", [
                    "link_count": String(link.linkCount),
                    "cluster_total": String(link.clusterTotal),
                    "cluster_label": label,
                    "hour_label": link.band.startLabel,
                ]))
                voicedByMirror = .clusterHourLink
            } else if let top = m.topCluster, let label = top.id.label {
                blocks.append(t.fill("mirror_line.largest_cluster", [
                    "cluster_label": label,
                    "cluster_count": String(top.count),
                    "logged_total": String(m.loggedTotal),
                ]))
                voicedByMirror = .clusterDominates
            }
            let observed = StudyDetectors.observations(
                findings.filter { $0.id != voicedByMirror })
            for finding in observed {
                blocks.append(t.fill(finding.observation.templateID,
                                     finding.observation.slots))
            }
            let answerRows: [JSONValue] = answers.map {
                .object(["detector_id": .string($0.detectorId.rawValue),
                         "text": .string($0.text)])
            }
            return visible(blocks, data: .object(["answers": .array(answerRows)]))

        case .doors:
            guard let sort = m.sort else { return hidden() }
            var blocks: [StudyReport.Block?] = [t.fill("doors.provenance", [:])]
            // less-cluster → one door. A cluster whose entries live in one
            // band gets the window handoff (the projection is renderer
            // arithmetic: the band's share of the week). Otherwise the
            // sharper-question door applies, wording supplied by the pack's
            // `sharper_questions` map (the Wave 1 retro amendment, threaded
            // by WP5) — a less-cluster with no entry there and no hour link
            // gets no door, exactly as slot-or-die always rendered it.
            for entry in sort.lessClusters {
                if let link = m.hourLink(for: entry.id) {
                    let bandCount = m.bandCounts[link.band] ?? 0
                    blocks.append(t.fill("doors.window_handoff", [
                        "band_start": link.band.startLabel,
                        "band_end": link.band.endLabel,
                        "pct": StudyFormat.percent(
                            m.reachesTotal == 0 ? 0 : Double(bandCount) / Double(m.reachesTotal)),
                    ]))
                } else {
                    var slots = ["cluster_count": String(entry.count)]
                    if let sharper = sharperQuestions[entry.id] {
                        slots["sharper"] = sharper
                    }
                    blocks.append(t.fill("doors.sharper_question", slots))
                }
            }
            // more → the mirror steps aside.
            for entry in sort.moreClusters {
                guard let label = entry.id.label else { continue }
                blocks.append(t.fill("doors.skip_mirror_protection",
                                     ["cluster_label": label,
                                      "cluster_count": String(entry.count)]))
            }
            // same → none. (doors.no_change_keep_watching belongs to the
            // intention picker, not the report.)
            var seen = Set<String>()
            let deduped = blocks.compactMap { $0 }.filter { block in
                let key = block.templateID + "\u{0}" + block.text
                return seen.insert(key).inserted
            }
            return visible(deduped)

        case .shareCard:
            guard let pick = sharePick, let text = pick.reflection else { return hidden() }
            var stats: [String: JSONValue] = [
                "reaches": .int(m.reachesTotal),
                "skip_rate_pct": .int(Int((m.skipRate * 100).rounded())),
                "thread_count": .int(m.threadCount),
            ]
            if let peak = m.peakHour {
                stats["peak_hour"] = .string(StudyFormat.hourLabel(peak))
            }
            return visible([
                t.fill("share_card.title", ["title_quote": text]),
                t.fill("share_card.subtitle", ["week_index": String(week.study.weekIndex),
                                               "app": app]),
            ], data: .object(["share_stats": .object(stats)]))

        case .intention:
            guard let intention = week.closing?.intention else { return hidden() }
            return visible([
                t.fill("intention.prompt", ["app": app]),
                t.fill("intention.echo", ["intention_quote": intention.text]),
            ])

        case .fullRecord:
            guard m.sort != nil else { return hidden() }
            var pileNameByReflection: [String: String] = [:]
            for pile in m.validPiles {
                for id in pile.reflectionIds {
                    pileNameByReflection[id.uuidString.lowercased()] = pile.name
                }
            }
            let assignments = week.clusters?.assignments ?? [:]
            func entries(for cluster: ClusterID) -> [JSONValue] {
                week.loggedReaches
                    .filter { assignments[$0.id.uuidString.lowercased()] == cluster }
                    .sorted { $0.at < $1.at }
                    .map { reach in
                        var row: [String: JSONValue] = [
                            "id": .string(reach.id.uuidString.lowercased()),
                            "at": .string(StudyFormat.timeCaption(reach.at)),
                            "text": .string(reach.reflection ?? ""),
                        ]
                        if let pile = pileNameByReflection[reach.id.uuidString.lowercased()] {
                            row["pile"] = .string(pile)
                        }
                        return .object(row)
                    }
            }
            var groups: [JSONValue] = m.orderedClusters.map { entry in
                .object(["cluster_id": .string(entry.id.rawValue),
                         "label": .string(entry.id.label ?? ""),
                         "count": .int(entry.count),
                         "entries": .array(entries(for: entry.id))])
            }
            // Unclassified reflections stay in the record (it is the FULL
            // record) but carry no label — the id never becomes a sentence.
            let unclassifiedCount = m.clusterCounts[.unclassified] ?? 0
            if unclassifiedCount > 0 {
                groups.append(.object(["cluster_id": .string(ClusterID.unclassified.rawValue),
                                       "count": .int(unclassifiedCount),
                                       "entries": .array(entries(for: .unclassified))]))
            }
            return visible([
                t.fill("full_record.headline", ["logged_total": String(m.loggedTotal)]),
            ], data: .object(["record_groups": .array(groups)]))

        case .footer:
            return visible([
                t.fill("footer.provenance", [
                    "date_range": StudyFormat.dateRange(startsOn: week.study.startsOn,
                                                        endsOn: week.study.endsOn),
                ]),
            ])

        case .delta:
            // Week 2+ material; a stub hidden in v1 either way.
            return hidden()

        case .archive:
            // The on-device archive stub.
            return hidden()
        }
    }

    // MARK: - Helpers

    private static func chip(for reach: WeekInstance.Reach,
                             metrics m: StudyMetrics) -> StudyReport.Chip {
        var caption = StudyFormat.timeCaption(reach.at)
        if let cluster = m.cluster(of: reach.id), let label = cluster.label {
            caption += " \u{00B7} \(label)"
        }
        return StudyReport.Chip(reflectionID: reach.id.uuidString.lowercased(),
                                text: reach.reflection ?? "",
                                caption: caption)
    }

    /// The baseline answer the tension line quotes: the pack's "hope"
    /// question, identified by its `question_id` prefix ("hope_to_see",
    /// "hoping_to_find", …), falling back to the first answer. The contract
    /// has no structural marker for the hope question — flagged as a WP0
    /// gap in the WP3 report.
    private static func baselineHopeAnswer(_ week: WeekInstance) -> WeekInstance.BaselineAnswer? {
        guard let answers = week.baseline?.answers, !answers.isEmpty else { return nil }
        return answers.first { $0.questionId.hasPrefix("hop") } ?? answers.first
    }

    private static func weekdayName(of dayIndex: Int, week: WeekInstance) -> String? {
        let parts = week.study.startsOn.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let start = StudyFormat.calendar.date(from: DateComponents(
                  year: parts[0], month: parts[1], day: parts[2])),
              let day = StudyFormat.calendar.date(byAdding: .day, value: dayIndex, to: start)
        else { return nil }
        return StudyMetrics.weekdayName(of: day)
    }
}
