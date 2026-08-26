import Foundation

/// The report view's model (0083 WP7): a decoded `StudyReport` document
/// unpacked into render-ready sections. The document is the ONLY input —
/// no store, no renderer, no `WeekInstance`. Every sentence the view shows
/// is a block/chip/data string lifted verbatim from the document; the only
/// other text is chrome the design boards specify, and all of it funnels
/// through `ReportChrome` so `ReportViewTests` can walk the whole inventory
/// and prove nothing was invented.
///
/// Hidden sections produce NOTHING here — no section model, no kicker. The
/// entire hidden set collapses into the meta `hidden_note`, surfaced as one
/// quiet line (`hiddenNote`).
struct StudyReportModel {
    let document: StudyReport
    /// Visible sections only, in document order (which the renderer pins to
    /// `SectionKey.canonicalOrder` — the structural test re-asserts it here).
    let sections: [ReportSectionModel]
    /// The one quiet line for everything that is not shown.
    let hiddenNote: String?

    var appName: String { document.meta.appName }
    var weekIndex: Int { document.meta.weekIndex }
    var dateRange: String { document.meta.dateRange }

    init(document: StudyReport) {
        self.document = document
        self.hiddenNote = document.meta.hiddenNote

        let weekdayOffset = ReportChrome.weekdayOffset(startsOn: document.meta.startsOn)
        var ordinal = 0
        var built: [ReportSectionModel] = []
        for section in document.sections where !section.hidden {
            let kicker: String?
            if let name = ReportChrome.numberedSectionNames[section.key] {
                ordinal += 1
                kicker = ReportChrome.numberedKicker(ordinal: ordinal, name: name)
            } else {
                kicker = ReportChrome.plainKicker(for: section.key, meta: document.meta)
            }
            built.append(ReportSectionModel(
                key: section.key,
                kicker: kicker,
                blocks: section.blocks ?? [],
                chips: section.chips ?? [],
                payload: Self.payload(for: section, weekdayOffset: weekdayOffset)))
        }
        self.sections = built
    }

    // MARK: - Payloads

    private static func payload(for section: StudyReport.Section,
                                weekdayOffset: Int) -> ReportPayload {
        let data = section.data?.objectValue ?? [:]
        switch section.key {
        case .sortSummary:
            guard let tallies = data["sort_tallies"]?.objectValue else { return .none }
            return .sortTallies(more: tallies["more"]?.intValue ?? 0,
                                same: tallies["same"]?.intValue ?? 0,
                                less: tallies["less"]?.intValue ?? 0)

        case .counts:
            guard let byDay = data["by_day"]?.arrayValue?.compactMap(\.intValue),
                  !byDay.isEmpty
            else { return .none }
            return .days(dayBars(byDay: byDay, blocks: section.blocks ?? [],
                                 offset: weekdayOffset))

        case .rhythm:
            guard let byHour = data["by_hour"]?.arrayValue?.compactMap(\.intValue),
                  byHour.count == 24
            else { return .none }
            return .hours(values: byHour,
                          highlighted: highlightedHours(blocks: section.blocks ?? []))

        case .reasons:
            guard let threads = data["threads"]?.arrayValue else { return .none }
            let maxCount = threads.compactMap { $0.objectValue?["count"]?.intValue }.max() ?? 1
            let rows = threads.enumerated().compactMap { index, value -> ReportThread? in
                guard let row = value.objectValue,
                      let label = row["label"]?.stringValue,
                      let count = row["count"]?.intValue
                else { return nil }
                return ReportThread(
                    clusterID: row["cluster_id"]?.stringValue ?? "",
                    label: label,
                    count: count,
                    fraction: maxCount > 0 ? Double(count) / Double(maxCount) : 0,
                    verdict: (row["verdict"]?.stringValue).flatMap(ReportVerdict.init),
                    tintIndex: index)
            }
            return rows.isEmpty ? .none : .threads(rows)

        case .shareCard:
            guard let stats = data["share_stats"]?.objectValue else { return .none }
            var rows: [ReportShareStat] = []
            if let reaches = stats["reaches"]?.intValue {
                rows.append(.init(value: String(reaches),
                                  label: ReportChrome.statReaches,
                                  provenance: .dataDerived, accented: false))
            }
            if let peak = stats["peak_hour"]?.stringValue {
                rows.append(.init(value: peak, label: ReportChrome.statPeakHour,
                                  provenance: .document, accented: false))
            }
            if let skip = stats["skip_rate_pct"]?.intValue {
                rows.append(.init(value: "\(skip)%", label: ReportChrome.statSkipRate,
                                  provenance: .dataDerived, accented: true))
            }
            if let threads = stats["thread_count"]?.intValue {
                rows.append(.init(value: String(threads),
                                  label: ReportChrome.statThreads,
                                  provenance: .dataDerived, accented: false))
            }
            return rows.isEmpty ? .none : .shareStats(rows)

        case .fullRecord:
            guard let groups = data["record_groups"]?.arrayValue else { return .none }
            let rows = groups.enumerated().compactMap { index, value -> ReportRecordGroup? in
                guard let row = value.objectValue,
                      let count = row["count"]?.intValue
                else { return nil }
                let entries = (row["entries"]?.arrayValue ?? []).compactMap { entry -> ReportRecordEntry? in
                    guard let e = entry.objectValue,
                          let id = e["id"]?.stringValue,
                          let at = e["at"]?.stringValue,
                          let text = e["text"]?.stringValue
                    else { return nil }
                    return ReportRecordEntry(id: id, at: at, text: text)
                }
                return ReportRecordGroup(
                    clusterID: row["cluster_id"]?.stringValue ?? "",
                    // Absent for unclassified, whose id never becomes a label.
                    label: row["label"]?.stringValue,
                    count: count,
                    entries: entries,
                    tintIndex: index)
            }
            return rows.isEmpty ? .none : .record(rows)

        case .header, .quotes, .answersEcho, .anomalies, .doors, .intention,
             .footer, .delta, .archive:
            return .none
        }
    }

    /// The counts chart: one bar per day. Day 0's weekday comes from the
    /// document's `starts_on` via the threaded offset (post-Wave-2
    /// amendment; a document without the field is a Monday-start fixture).
    /// The outlier bar is found from the callout block's own slots
    /// (weekday name + count), never recomputed.
    private static func dayBars(byDay: [Int],
                                blocks: [StudyReport.Block],
                                offset: Int) -> [ReportDay] {
        var outlierIndex: Int?
        if let callout = blocks.first(where: { $0.templateID == "counts.callout" }),
           let weekday = callout.slots?["outlier_weekday"],
           let count = callout.slots?["outlier_count"].flatMap(Int.init) {
            outlierIndex = byDay.indices.first {
                byDay[$0] == count
                    && ReportChrome.weekdayName(forDayIndex: $0, offset: offset) == weekday
            }
        }
        return byDay.enumerated().map { index, value in
            ReportDay(label: ReportChrome.dayLetter(forDayIndex: index, offset: offset),
                      value: value,
                      isOutlier: index == outlierIndex)
        }
    }

    /// The rhythm chart's highlighted band, parsed from the band-share
    /// block's own hour labels ("5 PM"…"10 PM" → hours 17..<22). The late
    /// band spans midnight, so the range may wrap. No labels, no highlight.
    private static func highlightedHours(blocks: [StudyReport.Block]) -> Set<Int> {
        guard let block = blocks.first(where: { $0.templateID == "rhythm.band_share" }),
              let start = block.slots?["band_start"].flatMap(hour(fromLabel:)),
              let end = block.slots?["band_end"].flatMap(hour(fromLabel:))
        else { return [] }
        if start < end { return Set(start..<end) }
        return Set(start..<24).union(Set(0..<end))
    }

    /// "10 PM" → 22, "12 AM" → 0, "12 PM" → 12. Nil for anything else.
    static func hour(fromLabel label: String) -> Int? {
        let parts = label.split(separator: " ")
        guard parts.count == 2, let h12 = Int(parts[0]), (1...12).contains(h12)
        else { return nil }
        switch parts[1] {
        case "AM": return h12 % 12
        case "PM": return (h12 % 12) + 12
        default: return nil
        }
    }
}

// MARK: - Section model

struct ReportSectionModel: Identifiable {
    let key: SectionKey
    /// The section's chrome label ("01 · THE COUNT"). Nil for the cover and
    /// the footer, which carry their own chrome.
    let kicker: String?
    let blocks: [StudyReport.Block]
    let chips: [StudyReport.Chip]
    let payload: ReportPayload

    var id: String { key.rawValue }

    /// The section's first `*.headline` block, given display prominence.
    var headlineBlock: StudyReport.Block? {
        blocks.first { $0.templateID.hasSuffix(".headline") }
    }

    /// Everything except the headline, in document order.
    var bodyBlocks: [StudyReport.Block] {
        blocks.filter { !$0.templateID.hasSuffix(".headline") }
    }
}

enum ReportPayload {
    case none
    case sortTallies(more: Int, same: Int, less: Int)
    case days([ReportDay])
    case hours(values: [Int], highlighted: Set<Int>)
    case threads([ReportThread])
    case shareStats([ReportShareStat])
    case record([ReportRecordGroup])
}

struct ReportDay: Identifiable {
    let label: String
    let value: Int
    let isOutlier: Bool
    var id: String { label + String(value) + (isOutlier ? "*" : "") }
}

enum ReportVerdict: String {
    case more, same, less

    /// The tag's chrome text (design: MORE / SAME / LESS).
    var tag: String {
        switch self {
        case .more: return ReportChrome.verdictMore
        case .same: return ReportChrome.verdictSame
        case .less: return ReportChrome.verdictLess
        }
    }
}

struct ReportThread: Identifiable {
    let clusterID: String
    let label: String
    let count: Int
    /// Bar width relative to the largest thread.
    let fraction: Double
    let verdict: ReportVerdict?
    let tintIndex: Int
    var id: String { clusterID }
}

struct ReportShareStat: Identifiable {
    enum Provenance { case document, dataDerived }
    let value: String
    let label: String
    let provenance: Provenance
    /// The design golds one chip (turn-backs there, skip rate here per D2).
    let accented: Bool
    var id: String { label }
}

struct ReportRecordEntry: Identifiable {
    let id: String
    let at: String
    let text: String
}

struct ReportRecordGroup: Identifiable {
    let clusterID: String
    /// Nil for unclassified — the id never becomes a sentence or a label.
    let label: String?
    let count: Int
    let entries: [ReportRecordEntry]
    let tintIndex: Int
    var id: String { clusterID }
}

// MARK: - Chrome (every view-authored string, in one place)

/// The report's chrome vocabulary — the ONLY strings the view may show that
/// are not lifted verbatim from the document. Each is specified by the
/// design boards (1c / 3a); `ReportViewTests` walks the model's full line
/// inventory against this list, so a string added anywhere else fails the
/// no-invented-text test.
enum ReportChrome {
    // Cover (board 1c "Cover").
    static let coverKicker = "STUDY REPORT"
    static let share = "Share"
    static func coverTitle(weekIndex: Int) -> String { "Week \(weekIndex):" }
    static func coverDateLine(_ dateRange: String) -> String {
        "\(dateRange) · 7 days · one mirror"
    }

    /// Numbered section names, board 1c's labels (the sorted variant 3a
    /// renumbers because `sort_summary` joins at the top — numbering is
    /// computed over the sections actually visible, exactly as the boards
    /// do between 1c and 3a).
    static let numberedSectionNames: [SectionKey: String] = [
        .sortSummary: "WHERE YOU POINTED YOURSELF",
        .counts: "THE COUNT",
        .rhythm: "THE RHYTHM",
        .reasons: "WHY YOU REACHED",
        .quotes: "IN YOUR WORDS",
        .anomalies: "WHAT THE MIRROR NOTICED",
        .doors: "IF YOU WANTED",
    ]

    static func numberedKicker(ordinal: Int, name: String) -> String {
        String(format: "%02d · %@", ordinal, name)
    }

    /// Unnumbered kickers, per board. Nil for sections that carry their own
    /// chrome (cover, footer) and for anything the design leaves bare.
    static func plainKicker(for key: SectionKey, meta: StudyReport.Meta) -> String? {
        switch key {
        case .answersEcho: return "DAY 0 → DAY 7"
        case .shareCard:
            return "WEEK \(meta.weekIndex) · \(meta.appName) · YOUR REFLECTION"
        case .intention: return "WEEK \(meta.weekIndex + 1) · IF YOU WANT ONE"
        case .fullRecord: return "THE FULL RECORD"
        default: return nil
        }
    }

    // The count block's unit word (board 1c: "191 reaches").
    static let reachesUnit = "reaches"

    // Verdict tags and sort-tally labels.
    static let verdictMore = "MORE"
    static let verdictSame = "SAME"
    static let verdictLess = "LESS"

    // Share-card stat labels (board 1c "08"; skip rate per gate D2).
    static let statReaches = "reaches"
    static let statPeakHour = "peak hour"
    static let statSkipRate = "skip rate"
    static let statThreads = "threads"
    static let markLine = "IMPULSE MIRROR"

    // Chart axes. Day 0's weekday comes from the document's `starts_on`
    // (studies start any day); a document without one is a Monday-start
    // fixture from before the field existed, so offset 0.
    static let dayLetters = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    static let weekdayNames = ["Monday", "Tuesday", "Wednesday", "Thursday",
                               "Friday", "Saturday", "Sunday"]
    static let hourAxisLabels = ["12 AM", "6 AM", "12 PM", "6 PM", "11 PM"]

    /// 0 = Monday. Parsed in UTC to match the renderer's wall-clock
    /// convention; unparsable or absent falls back to Monday.
    static func weekdayOffset(startsOn: String?) -> Int {
        guard let startsOn else { return 0 }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        guard let date = formatter.date(from: startsOn) else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return (calendar.component(.weekday, from: date) + 5) % 7
    }

    static func dayLetter(forDayIndex index: Int, offset: Int = 0) -> String {
        dayLetters[(index + offset) % dayLetters.count]
    }

    static func weekdayName(forDayIndex index: Int, offset: Int = 0) -> String {
        weekdayNames[(index + offset) % weekdayNames.count]
    }

    /// Observation numerals (board 1c "06": i, ii, iii, iv).
    static func roman(_ n: Int) -> String {
        let numerals = ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x"]
        return (1...numerals.count).contains(n) ? numerals[n - 1] : String(n)
    }

    /// The thread count marker ("×41").
    static func countTag(_ n: Int) -> String { "×\(n)" }
}

// MARK: - Line inventory (for the no-invented-text test)

/// One rendered line and where its text came from. `ReportViewTests` walks
/// this inventory: `.document` lines must appear verbatim in the document,
/// `.chrome` lines must appear in `ReportChrome`'s vocabulary, and
/// `.dataDerived` lines must be pure numeric formatting of data values.
struct ReportLine: Equatable {
    enum Provenance { case document, chrome, dataDerived }
    let text: String
    let provenance: Provenance
}

extension StudyReportModel {
    /// Every user-visible text line, in render order.
    var lines: [ReportLine] {
        var out: [ReportLine] = [
            ReportLine(text: ReportChrome.coverKicker, provenance: .chrome),
            ReportLine(text: ReportChrome.share, provenance: .chrome),
            ReportLine(text: ReportChrome.coverTitle(weekIndex: weekIndex), provenance: .chrome),
            ReportLine(text: appName, provenance: .document),
            ReportLine(text: ReportChrome.coverDateLine(dateRange), provenance: .chrome),
        ]
        for section in sections {
            if let kicker = section.kicker {
                out.append(ReportLine(text: kicker, provenance: .chrome))
            }
            out.append(contentsOf: section.blocks.map {
                ReportLine(text: $0.text, provenance: .document)
            })
            for chip in section.chips {
                out.append(ReportLine(text: chip.text, provenance: .document))
                if let caption = chip.caption {
                    out.append(ReportLine(text: caption, provenance: .document))
                }
            }
            out.append(contentsOf: payloadLines(section))
        }
        if let hiddenNote {
            out.append(ReportLine(text: hiddenNote, provenance: .document))
        }
        return out
    }

    private func payloadLines(_ section: ReportSectionModel) -> [ReportLine] {
        switch section.payload {
        case .none:
            // The anomalies section numbers its observation blocks.
            guard section.key == .anomalies else { return [] }
            return (1...max(section.blocks.count, 1)).map {
                ReportLine(text: ReportChrome.roman($0), provenance: .chrome)
            }
        case .sortTallies(let more, let same, let less):
            return [
                ReportLine(text: ReportChrome.verdictMore, provenance: .chrome),
                ReportLine(text: String(more), provenance: .dataDerived),
                ReportLine(text: ReportChrome.verdictSame, provenance: .chrome),
                ReportLine(text: String(same), provenance: .dataDerived),
                ReportLine(text: ReportChrome.verdictLess, provenance: .chrome),
                ReportLine(text: String(less), provenance: .dataDerived),
            ]
        case .days(let days):
            let total = days.reduce(0) { $0 + $1.value }
            return [ReportLine(text: String(total), provenance: .dataDerived),
                    ReportLine(text: ReportChrome.reachesUnit, provenance: .chrome)]
                + days.map { ReportLine(text: $0.label, provenance: .chrome) }
        case .hours:
            return ReportChrome.hourAxisLabels.map {
                ReportLine(text: $0, provenance: .chrome)
            }
        case .threads(let threads):
            return threads.flatMap { thread -> [ReportLine] in
                var rows = [
                    ReportLine(text: thread.label, provenance: .document),
                    ReportLine(text: ReportChrome.countTag(thread.count),
                               provenance: .dataDerived),
                ]
                if let verdict = thread.verdict {
                    rows.append(ReportLine(text: verdict.tag, provenance: .chrome))
                }
                return rows
            }
        case .shareStats(let stats):
            return stats.flatMap {
                [ReportLine(text: $0.value,
                            provenance: $0.provenance == .document ? .document : .dataDerived),
                 ReportLine(text: $0.label, provenance: .chrome)]
            } + [ReportLine(text: ReportChrome.markLine, provenance: .chrome)]
        case .record(let groups):
            return groups.flatMap { group -> [ReportLine] in
                var rows: [ReportLine] = []
                if let label = group.label {
                    rows.append(ReportLine(text: label, provenance: .document))
                }
                rows.append(ReportLine(text: ReportChrome.countTag(group.count),
                                       provenance: .dataDerived))
                for entry in group.entries {
                    rows.append(ReportLine(text: entry.at, provenance: .document))
                    rows.append(ReportLine(text: entry.text, provenance: .document))
                }
                return rows
            }
        }
    }
}

// MARK: - JSONValue access

extension JSONValue {
    var objectValue: [String: JSONValue]? {
        if case .object(let v) = self { return v }
        return nil
    }
    var arrayValue: [JSONValue]? {
        if case .array(let v) = self { return v }
        return nil
    }
    var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }
    var intValue: Int? {
        switch self {
        case .int(let v): return v
        case .double(let v): return Int(v)
        default: return nil
        }
    }
}
