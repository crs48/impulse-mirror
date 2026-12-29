import Foundation
import SwiftData

/// Writes the user's whole record into one JSON file for the share sheet: your
/// data is yours (0009). A plain user feature since 0086, in Settings' Privacy
/// section.
///
/// **The file explains itself (0094).** Whoever opens it, usually an AI
/// assistant, has nothing else to go on, and schema 8 misled them:
/// `intercepted` was read as "blocked", and a reach without a question as an
/// ignored one. So the words are plain, `ExportWords` explains them at the top,
/// and what the app does not record is said outright.
///
/// **Everything is counted once.** `reaches` holds what `MirrorStats.uncounted`
/// lets through, so its length is the mirror's own number; whatever else they
/// wrote is in `otherNotes`. `totals`, `apps`, `months` and `days` are added up
/// from those same rows (0093), and the tests hold them to it. A day without a
/// line was not tracked. A 0 on a tracked day is no proof of a quiet one, and
/// the notes say so: tracking is intent, and an app whose automation was never
/// set up has nothing but zeros (0077).
///
/// Nothing is redacted: the app lock covers the button instead (0054). Two kinds
/// of row are left out: the DEBUG fabrications, which are not the user's data,
/// and journal entries without words, which the journal does not show either.
///
/// ## Deferred: write off the main thread (0093)
///
/// All of it is read, held and written at once, on the main actor. A year of
/// 100 reaches a day takes 1.1s and 6.3MB on the simulator, where schema 8 took
/// 1.6s and 13.4MB in the same run. It grows with the history, and iOS 17 needs
/// about five times as long. Most of that is SwiftData handing over the rows, so
/// a faster writer would not cure it: a background `ModelActor` would, fetching
/// in pages and writing line by line. Until a multi-year store is worth that,
/// `ExportReflectionsRow` latches.
enum ReflectionsExport {
    /// One line per format. 9 (0094): notes and sums first, plain words, and
    /// `otherNotes` apart from the reaches. 8 (0093): `apps` and `days` joined.
    /// 7 (0093): wordless rows too, and `reflections` became `reaches`.
    /// 6 (0087): `event`. 5 (0054): no `opens`, nothing redacted.
    private static let schemaVersion = 9

    /// What went into the file, so the share drawer can say it before the file
    /// leaves the device (0093). Taken from the rows that were written, never
    /// from a second fetch: a number that disagrees with the file would be worse
    /// than none.
    struct Written {
        let url: URL
        /// How many lines `reaches` has: the number the mirror shows.
        let reaches: Int
        /// How many lines `otherNotes` has.
        let notes: Int
        /// `answered` in the file's totals: reaches with a reflection.
        let withWords: Int
        /// The first and the last entry of either kind.
        let earliest: Date?
        let latest: Date?
        let bytes: Int
        /// The same log as a message to an AI assistant, made from the same rows.
        let ask: AskText.Message

        /// Every entry in the file.
        var rows: Int { reaches + notes }
    }

    private static var exportURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("impulse-mirror-export.json")
    }

    /// Remove the exported file once the share sheet closes (0054 review): the
    /// full-text JSON should not outlive its Face ID gated moment in tmp.
    static func cleanup() {
        try? FileManager.default.removeItem(at: exportURL)
    }

    /// Nil when anything goes wrong. An empty or partial file would pass for the
    /// whole record.
    @MainActor
    static func write(ctx: ModelContext,
                      now: Date = Date(),
                      timeZone: TimeZone = .current) -> Written? {
        do {
            let clock = Clock(timeZone)
            let (allApps, rows) = try read(ctx, clock: clock)
            let reaches = rows.filter { !$0.isNote }
            let notes = rows.filter(\.isNote)

            var totals = Tally()
            for reach in reaches {
                totals.add(reach)
                reach.app.tally.add(reach)
                reach.app.days[reach.time.day, default: Counts()].add(reach.question)
            }
            let apps = allApps.filter { $0.isTrackingKnown || $0.tally.counts.reaches > 0 }
                .sorted { $0.name < $1.name }
            let (months, days, walk) = calendarLines(for: apps, reaches: reaches, now: now, clock: clock)

            var file = File()
            file.add("aboutThisFile", spread(try ExportWords.about.map { ($0, try json($1)) }))
            file.add("schemaVersion", "\(schemaVersion)")
            file.add("exportedAt", quoted(clock.time(now).text))
            file.add("timeZone", try json(timeZone.identifier))
            file.add("totals", spread(totals.counts.fields + [
                ("firstReach", reaches.last.map { quoted($0.time.text) } ?? null),
                ("lastReach", reaches.first.map { quoted($0.time.text) } ?? null),
                ("otherNotes", "\(notes.count)"),
            ] + totals.whenFields))
            file.add("apps", lines: apps) { line(for: $0, clock: clock) }
            file.add("months", lines: months) { $0 }
            file.add("days", lines: days) { $0 }
            try file.add("reaches", lines: reaches, line(forReach:))
            try file.add("otherNotes", lines: notes, line(forNote:))

            let data = file.finish()
            try data.write(to: exportURL)
            return Written(url: exportURL,
                           reaches: reaches.count,
                           notes: notes.count,
                           withWords: totals.counts.answered,
                           earliest: rows.last?.at,
                           latest: rows.first?.at,
                           bytes: data.count,
                           ask: AskText.make(apps: apps, rows: rows, totals: totals.counts,
                                             walk: walk, clock: clock, now: now))
        } catch {
            return nil
        }
    }

    // MARK: - Lines, with their keys in the order the file shows them

    private static func line(for app: App, clock: Clock) -> String {
        let periods = app.periods.map { period in
            object([("from", quoted(clock.time(period.from).text)),
                    ("to", period.to.map { quoted(clock.time($0).text) } ?? null)])
        }
        return object([("app", app.nameJSON), ("appId", app.idJSON)]
                      + app.tally.counts.fields
                      + [("daysTracked", app.isTrackingKnown ? "\(app.daysTracked)" : null),
                         ("tracked", app.isTrackingKnown ? list(periods) : null)]
                      + app.tally.whenFields)
    }

    /// The weeks and months the log covers, oldest first, and how many days each
    /// month has. A week is named by its Monday.
    struct Walk {
        var weeks: [String] = []
        var months: [(name: String, length: Int)] = []
    }

    /// The lines of `months` and `days`, in order: the calendar is walked once,
    /// and every app is asked about every day. Weeks and months are added up from
    /// those days, and an app's `daysTracked` from its months.
    private static func calendarLines(for apps: [App], reaches: [Row], now: Date,
                                      clock: Clock) -> (months: [String], days: [String], walk: Walk) {
        var walk = Walk()
        let starts = apps.flatMap { $0.periods.map(\.from) } + reaches.suffix(1).map(\.at)
        guard var day = starts.min().map(clock.startOfDay) else { return ([], [], walk) }
        let last = max(now, reaches.first?.at ?? now)

        var days: [String] = []
        while day <= last {
            let next = clock.startOfNextDay(day)
            guard next > day else { break }
            let date = clock.time(day).day
            let month = String(date.prefix(7))
            if walk.months.last?.name != month { walk.months.append((month, clock.daysInMonth(day))) }
            if walk.weeks.isEmpty || clock.time(day).weekday == 0 { walk.weeks.append(clock.monday(of: day)) }
            let week = walk.weeks[walk.weeks.count - 1]
            for app in apps {
                let tracked = app.secondsTracked(from: day, to: next, now: now)
                let counts = app.days[date]
                // A reach proves its day was tracked (0077): it has a line even
                // when no period covers it, or the days would not add up.
                guard tracked != nil || counts != nil else { continue }
                // Half a second of slack for sums of floating-point seconds.
                let isWholeDay = (tracked ?? 0) >= next.timeIntervalSince(day) - 0.5
                app.months[month, default: Span()].add(counts ?? Counts(), isWholeDay: isWholeDay)
                app.weeks[week, default: Span()].add(counts ?? Counts(), isWholeDay: isWholeDay)
                guard app.isTrackingKnown else { continue }
                days.append(object([("date", quoted(date)), ("app", app.nameJSON)]
                                   + (counts ?? Counts()).fields
                                   + [("trackedAllDay", isWholeDay ? "true" : "false")]))
            }
            day = next
        }

        let months = walk.months.flatMap { month in
            apps.compactMap { app in
                app.months[month.name].map {
                    object([("month", quoted(month.name)), ("app", app.nameJSON)]
                           + $0.counts.fields
                           + [("daysTracked", app.isTrackingKnown ? "\($0.days)" : null)])
                }
            }
        }
        return (months, days, walk)
    }

    private static func line(forReach row: Row) throws -> String {
        object([("time", quoted(row.time.text)),
                ("app", row.app.nameJSON),
                ("question", quoted(row.question)),
                ("reflection", try row.words.map(json) ?? null),
                ("reflectionEntry", row.entry.map(quoted) ?? null),
                ("recorded", quoted(row.origin))])
    }

    private static func line(forNote row: Row) throws -> String {
        object([("time", quoted(row.time.text)),
                ("app", row.app.nameJSON),
                ("kind", quoted(row.origin)),
                ("reflection", try row.words.map(json) ?? null),
                ("reflectionEntry", row.entry.map(quoted) ?? null)])
    }

    // MARK: - Counting

    /// The three numbers, named and meant the same wherever something is counted.
    struct Counts {
        var reaches = 0
        var asked = 0
        var answered = 0

        /// From the word the row carries, so that counting the words in the list
        /// gives these same numbers.
        mutating func add(_ question: String) {
            reaches += 1
            if question != ExportWords.notAsked { asked += 1 }
            if question == ExportWords.answered { answered += 1 }
        }

        fileprivate var fields: [Field] {
            [("reaches", "\(reaches)"), ("asked", "\(asked)"), ("answered", "\(answered)")]
        }
    }

    /// What is added up for the whole file and again for each app.
    struct Tally {
        var counts = Counts()
        private(set) var byHour = [Int](repeating: 0, count: 24)
        private(set) var byWeekday = [Int](repeating: 0, count: 7)

        mutating func add(_ reach: Row) {
            counts.add(reach.question)
            byHour[reach.time.hour] += 1
            byWeekday[reach.time.weekday] += 1
        }

        fileprivate var whenFields: [Field] {
            [("reachesByHour", list(byHour.map(String.init))),
             ("reachesByWeekday", object(zip(Clock.weekdays, byWeekday).map { ($0, "\($1)") }))]
        }
    }

    /// A week or a month of one app.
    struct Span {
        private(set) var counts = Counts()
        /// Days with some tracking, and those of them tracked from start to end.
        private(set) var days = 0
        private(set) var wholeDays = 0

        mutating func add(_ day: Counts, isWholeDay: Bool) {
            counts.reaches += day.reaches
            counts.asked += day.asked
            counts.answered += day.answered
            days += 1
            if isWholeDay { wholeDays += 1 }
        }
    }

    // MARK: - Reading the store

    /// One app as the file knows it. A class, so that its rows, days and months
    /// all speak of the same one: apps are told apart by which row of the store
    /// they are, never by a name or an id that two of them may share.
    final class App {
        let displayName: String
        let idJSON: String
        /// Oldest first. Empty for an app whose tracking periods are not known,
        /// such as one added on the Mac.
        let periods: [(from: Date, to: Date?)]
        /// Who came first, for apps that share a name.
        let since: (Date, Int, String)

        /// Set by `nameApart`, and unique within the file.
        var name = ""
        var nameJSON = null
        var isInFile: Bool
        var tally = Tally()
        var days: [String: Counts] = [:]
        var weeks: [String: Span] = [:]
        var months: [String: Span] = [:]

        var isTrackingKnown: Bool { !periods.isEmpty }
        var daysTracked: Int { months.values.reduce(0) { $0 + $1.days } }

        /// `ids` name the app outside this file, best first. An empty one is
        /// none (0093 review).
        init(name: String, ids: [String?], periods: [(from: Date, to: Date?)] = [],
             since: (Date, Int, String)) throws {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            displayName = name.isEmpty ? "Unknown app" : name
            idJSON = try ids.compactMap { $0 }.first { !$0.isEmpty }.map(json) ?? null
            self.periods = periods.sorted {
                ($0.from, $0.to ?? .distantFuture) < ($1.from, $1.to ?? .distantFuture)
            }
            self.since = since
            isInFile = !periods.isEmpty
        }

        convenience init(_ target: Target) throws {
            try self.init(name: target.displayName,
                          ids: [target.catalogKey, target.urlScheme, target.bundleIdentifier],
                          periods: target.periods.map { ($0.start, $0.end) },
                          since: (target.trackedSince, target.sortOrder, target.id.uuidString))
        }

        convenience init(_ site: WebTarget) throws {
            try self.init(name: site.displayName, ids: [site.host],
                          since: (site.trackedSince, site.sortOrder, site.id.uuidString))
        }

        /// How long the app was tracked between `start` and `end`, nil for not at
        /// all. Zero is not nil: a mirror added a moment ago was tracked today.
        ///
        /// Added up, because a removal and a re-add can fall on one day (0093
        /// review). `now` cuts an open period off, so the day of the export is
        /// never whole.
        func secondsTracked(from start: Date, to end: Date, now: Date) -> TimeInterval? {
            var seconds: TimeInterval?
            for period in periods {
                let close = min(period.to ?? now, now)
                guard close >= period.from, close >= start, period.from < end else { continue }
                seconds = (seconds ?? 0)
                    + min(close, end).timeIntervalSince(max(period.from, start))
            }
            return seconds
        }
    }

    /// One stored reach or note, ready to be written. A class, because sorting a
    /// year of them as structs took as long as reading them.
    final class Row {
        let at: Date
        let id: UUID
        let app: App
        let time: Clock.Time
        let isNote: Bool
        /// `recorded` of a reach, `kind` of a note.
        let origin: String
        let question: String
        let words: String?
        let entry: String?

        init(_ reach: Reach, surface: String, origin: String, app: App, clock: Clock) {
            at = reach.at
            id = reach.id
            self.app = app
            time = clock.time(at)
            isNote = MirrorStats.uncounted.contains(surface)
            self.origin = origin
            let text = reach.reflection?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            words = text.isEmpty ? nil : text
            entry = text.isEmpty ? nil : ExportWords.entry(reach.inputKind)
            // Words are an answer even where no question was shown for them.
            question = !text.isEmpty ? ExportWords.answered
                : reach.intercepted ? ExportWords.notAnswered : ExportWords.notAsked
        }
    }

    /// Everything the store holds, reaches without words too (0093), newest
    /// first. That includes web reflections no screen can show any more: this is
    /// their only way out (0086).
    @MainActor
    private static func read(_ ctx: ModelContext, clock: Clock) throws -> (apps: [App], rows: [Row]) {
        let targets = try ctx.fetch(FetchDescriptor<Target>())
        let sites = try ctx.fetch(FetchDescriptor<WebTarget>())
        // Held until the rows are read: iOS 17 builds an app nobody holds anew
        // for every row, which took as long as the rest of the export together.
        defer { withExtendedLifetime((targets, sites)) {} }

        var apps: [PersistentIdentifier: App] = [:]
        for target in targets { apps[target.persistentModelID] = try App(target) }
        for site in sites { apps[site.persistentModelID] = try App(site) }
        let unknown = try App(name: "", ids: [], since: (.distantFuture, 0, ""))

        var rows: [Row] = []
        for reach in try ctx.fetch(FetchDescriptor<Reach>()) {
            let surface = reach.surface
            guard let origin = ExportWords.origin(of: reach.surfaceKind) else { continue }
            let id = reach.target?.persistentModelID ?? reach.webTarget?.persistentModelID
            let app = id.flatMap { apps[$0] } ?? unknown
            let row = Row(reach, surface: surface, origin: origin, app: app, clock: clock)
            // Opened and left blank, or deleted since: both leave a row behind.
            if origin == ExportWords.journal, row.words == nil { continue }
            app.isInFile = true
            rows.append(row)
        }
        // The id settles equal times, so the same data always gives the same file.
        rows.sort { $0.at == $1.at ? $0.id.uuidString < $1.id.uuidString : $0.at > $1.at }

        let inFile = (Array(apps.values) + [unknown]).filter(\.isInFile)
        try nameApart(inFile)
        return (inFile, rows)
    }

    /// `app` is all a line says about whose it is, so two apps with one name
    /// have to look different: whichever was added later gets a number, and
    /// never one that makes it look like another app, whenever that was added.
    private static func nameApart(_ apps: [App]) throws {
        var taken = Set(apps.map(\.displayName))
        var seen: Set<String> = []
        for app in apps.sorted(by: { $0.since < $1.since }) {
            app.name = app.displayName
            if !seen.insert(app.displayName).inserted {
                var number = 2
                repeat {
                    app.name = "\(app.displayName) (\(number))"
                    number += 1
                } while !taken.insert(app.name).inserted
            }
            app.nameJSON = try json(app.name)
        }
    }

    // MARK: - Local time

    /// The export's time zone. Always the Gregorian calendar: on a phone set to
    /// a Buddhist or Japanese one the dates would carry that calendar's year.
    struct Clock {
        struct Time {
            /// "2026-12-20T18:30:00-08:00".
            let text: String
            let hour: Int
            /// Index into `weekdays`.
            let weekday: Int
            /// Cut from `text`, so a reach always falls on the day it shows.
            var day: String { String(text.prefix(10)) }
        }

        static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

        private let calendar: Calendar
        private let style: Date.ISO8601FormatStyle

        init(_ timeZone: TimeZone) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            self.calendar = calendar
            style = Date.ISO8601FormatStyle(timeZone: timeZone)
                .year().month().day()
                .time(includingFractionalSeconds: false)
                .timeZone(separator: .colon)
        }

        func time(_ date: Date) -> Time {
            var text = date.formatted(style)
            // The system shortens a distance of zero to "Z", which reads as "not
            // local time".
            if text.hasSuffix("Z") { text = text.dropLast() + "+00:00" }
            let parts = calendar.dateComponents([.hour, .weekday], from: date)
            return Time(text: text, hour: parts.hour ?? 0, weekday: ((parts.weekday ?? 2) + 5) % 7)
        }

        func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

        /// The day the week of `day` began.
        func monday(of day: Date) -> String {
            time(calendar.date(byAdding: .day, value: -time(day).weekday, to: day) ?? day).day
        }

        func daysInMonth(_ day: Date) -> Int { calendar.range(of: .day, in: .month, for: day)?.count ?? 31 }

        /// The start of the day again after adding one: where clocks change at
        /// midnight a day can begin at 01:00, and the next one does not.
        func startOfNextDay(_ day: Date) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: day) ?? day)
        }
    }

    // MARK: - JSON, with its keys in the order given
    //
    // `JSONEncoder` can only sort keys or leave their order to chance, and this
    // file is read from the top. It still encodes every text from the store, so
    // nothing anyone typed is escaped by hand.

    /// A key, and its value as JSON.
    fileprivate typealias Field = (key: String, value: String)

    private static let null = "null"

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return encoder
    }()

    /// For text from the store.
    private static func json(_ text: String) throws -> String {
        String(decoding: try encoder.encode(text), as: UTF8.self)
    }

    /// For text made here, times and fixed words, which hold nothing to escape.
    private static func quoted(_ text: String) -> String { "\"\(text)\"" }

    private static func list(_ values: [String]) -> String {
        "[" + values.joined(separator: ", ") + "]"
    }

    private static func object(_ fields: [Field]) -> String {
        "{" + fields.map { "\"\($0.key)\": \($0.value)" }.joined(separator: ", ") + "}"
    }

    /// Over several lines, for the two parts people read first.
    private static func spread(_ fields: [Field]) -> String {
        "{\n" + fields.map { "  \"\($0.key)\": \($0.value)" }.joined(separator: ",\n") + "\n}"
    }

    /// The whole file, its parts in the order they are added and every entry of a
    /// list on a line of its own: half the size of pretty-printing all of it, and
    /// easier to read by eye.
    private struct File {
        private var text = "{"
        private var isFirst = true

        mutating func add(_ key: String, _ value: String) {
            text += (isFirst ? "\n" : ",\n\n") + "\"\(key)\": " + value
            isFirst = false
        }

        mutating func add<Entry>(_ key: String, lines entries: [Entry],
                                 _ line: (Entry) throws -> String) rethrows {
            add(key, "[")
            var separator = "\n"
            for entry in entries {
                text += separator
                text += try line(entry)
                separator = ",\n"
            }
            text += entries.isEmpty ? "]" : "\n]"
        }

        mutating func finish() -> Data {
            text += "\n}\n"
            return Data(text.utf8)
        }
    }
}
