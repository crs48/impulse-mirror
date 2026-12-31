import Foundation

/// The Overview worked out (0094): what one period says about one set of apps.
///
/// Built once per change by `OverviewView` and only read after that. Nothing
/// here touches the store or the clock, so every rule on the page is testable
/// with a fixed calendar and a fixed `now`.
///
/// What counts is for `MirrorStats.uncounted` to say, here as everywhere, and a
/// stretch nobody was watching is absent rather than zero (0077): it draws no bar,
/// gets no row, and is never described as time in which you did not reach.
@MainActor
struct OverviewPage {
    struct Bar: Identifiable, Equatable {
        /// Its place on the axis, counted from the start of the period.
        let slot: Int
        let count: Int
        /// "Wednesday, December 9". For VoiceOver; the axis has the short form.
        let name: String
        /// Less than the week or the month it stands for: the dates cut it, it is
        /// not over yet, or nobody was watching on some of its days. So it is drawn
        /// faint, and `barNote` says why.
        var isPartial = false
        var id: Int { slot }
    }

    struct AppCount: Identifiable, Equatable {
        let id: UUID
        let name: String
        let count: Int
    }

    /// Something the user wrote, copied out of its `Reach` so the page stays
    /// one coherent moment even if the row changes behind it.
    struct Quote: Identifiable, Equatable {
        let id: UUID
        let text: String
        let app: String
        let at: Date
    }

    let period: OverviewPeriod
    let title: String
    let headline: String
    /// Only the bars that may be drawn. A missing slot is one nobody watched,
    /// or one that has not happened yet.
    let bars: [Bar]
    /// What a bar is, where the axis cannot say it, or which of them cannot be set
    /// beside the others.
    let barNote: String?
    /// Why some of the chart is blank, when a removed mirror is the reason.
    let blankNote: String?
    let comparison: String?
    /// Highest first. Empty when the page is about a single app.
    let byApp: [AppCount]
    /// "By app", or "By mirror" with one among them that the person named themself.
    let byAppTitle: String
    /// The same reaches by hour of the day. Only the hours that have any: the
    /// rest would be nothing to see, and for some of them nobody was watching.
    /// Empty at the Day scale, whose own bars are hours.
    let hours: [Bar]
    /// Any one day, to draw them on.
    let clock: OverviewPeriod
    let hoursNote: String?
    /// Newest first: why you reached, and what you noticed after closing.
    /// Two lists because they answer two questions (0087).
    let words: [Quote]
    let closeWords: [Quote]

    /// - Parameters:
    ///   - apps: every app the page can show, in the order it lists them.
    ///   - reaches: the rows inside `span(of:apps:filter:now:)` in any order, by
    ///     the app they belong to.
    init(period: OverviewPeriod, apps: [Target], filter: OverviewFilter = OverviewFilter(),
         reaches: [UUID: [Reach]], now: Date) {
        // What the page needs of a row, read off it once. A model is slow to
        // read, and a busy year holds forty thousand of them.
        struct Row {
            let reach: Reach
            let app: UUID
            let name: String
            let at: Date
        }
        let scope = filter.scope(of: apps)
        let names = Self.names(of: apps)
        let rows = scope.flatMap { app in
            let (id, name) = (app.id, names[app.id] ?? "")
            return (reaches[id] ?? []).map { Row(reach: $0, app: id, name: name, at: $0.at) }
        }
        func counted(in period: OverviewPeriod) -> [Row] {
            rows.filter { period.contains($0.at) && !MirrorStats.uncounted.contains($0.reach.surface) }
        }
        let reached = counted(in: period)
        let dates = reached.map(\.at)

        self.period = period
        title = period.title(now: now)

        // MARK: the bars
        let byHour = MirrorStats.byHour(dates, calendar: period.calendar)
        let counts = period.unit == .hour ? byHour
            : MirrorStats.counts(dates, in: period.slots.compactMap { $0 })
        let days = WatchedDays(scope, calendar: period.calendar)
        var bars: [Bar] = []
        var blank: [DateInterval] = []
        for (slot, span) in period.slots.enumerated() {
            // Only what has already come. `observed` says yes to next Friday
            // while a mirror is on, and a day that has not happened is no more a
            // zero than a day nobody watched.
            let past = span.flatMap { $0.start <= now ? $0 : nil }
            let watched = past.map { span in scope.contains { $0.observed(during: span) } } ?? false
            // A reach is always drawn, whatever the windows say: a chart that
            // hid one would disagree with the headline above it.
            if watched || counts[slot] > 0 {
                let seen = span.map { days?.part(of: $0) ?? (days: $0, hasGap: false) }
                bars.append(Bar(slot: slot, count: counts[slot],
                                name: period.name(ofSlot: slot, watched: seen?.days, now: now),
                                isPartial: seen.map { $0.hasGap || period.isPartial($0.days, now: now) } ?? false))
            } else if let past {
                blank.append(past)
            }
        }
        // On its own there is nothing it could be mistaken for a dip beside.
        if bars.count == 1 { bars[0].isPartial = false }
        self.bars = bars
        barNote = Self.barNote(bars, unit: period.unit)
        blankNote = Self.blankNote(blank, scope: scope, isAllBlank: bars.isEmpty,
                                   noun: period.unit.rawValue)

        let clock = OverviewPeriod(.day, containing: period.interval.start, calendar: period.calendar)
        self.clock = clock
        hours = period.unit == .hour ? [] : byHour.enumerated().filter { $0.element > 0 }.map {
            Bar(slot: $0.offset, count: $0.element, name: clock.name(ofSlot: $0.offset, now: now))
        }
        hoursNote = MirrorStats.clearPeakStart(byHour).map {
            "You reached most often \(DayPhrase.peakWindow(from: $0, calendar: period.calendar))."
        }

        // MARK: the sentences
        headline = Self.headline(count: reached.count, scope: scope, names: scope.compactMap { names[$0.id] },
                                 isAll: filter.isAll, period: period, now: now)
        if Self.canCompare(period, scope: scope, isAll: filter.isAll, now: now) {
            comparison = Self.comparison(count: reached.count,
                                         before: counted(in: period.previous).count, period: period)
        } else {
            comparison = nil
        }

        // MARK: the lists
        let perApp = reached.reduce(into: [UUID: Int]()) { $0[$1.app, default: 0] += 1 }
        byApp = scope.count < 2 ? [] : scope
            .filter { perApp[$0.id] != nil || $0.observed(during: period.interval) }
            .map { AppCount(id: $0.id, name: names[$0.id] ?? "", count: perApp[$0.id] ?? 0) }
            .enumerated()
            // Ties keep the home's order; `sorted` alone does not promise it.
            .sorted { $0.element.count == $1.element.count ? $0.offset < $1.offset
                                                           : $0.element.count > $1.element.count }
            .map(\.element)
        byAppTitle = scope.contains(where: \.isCustom) ? "By mirror" : "By app"

        // Every row that carries words, counted or not: a reflection started
        // from a mirror is not a reach, and is still something they said.
        let said = rows.compactMap { row -> (quote: Quote, afterClosing: Bool)? in
            guard period.contains(row.at), let text = row.reach.reflection, !text.isEmpty else { return nil }
            return (Quote(id: row.reach.id, text: text, app: row.name, at: row.at),
                    row.reach.surface == Surface.closeIntent.rawValue)
        }.sorted { $0.quote.at > $1.quote.at }
        words = said.filter { !$0.afterClosing }.map(\.quote)
        closeWords = said.filter(\.afterClosing).map(\.quote)
    }

    // MARK: - Comparing

    /// May this period be set beside the one before it?
    ///
    /// Only once it is over, and only when every app was watched through both.
    /// An unfinished week is always smaller than a whole one, and an app that
    /// was watched for half of either makes a difference nobody made.
    ///
    /// "All apps" leaves out an app that was not watched in either period: one
    /// removed in the spring is in neither total, and counting it here would
    /// end comparisons for good the first time a mirror was removed. An app
    /// chosen by name gets no such pass, and neither does one with no windows
    /// on record: its reaches are in the totals, and nothing says who was
    /// watching.
    static func canCompare(_ period: OverviewPeriod, scope: [Target], isAll: Bool, now: Date) -> Bool {
        guard period.isFinished(now: now) else { return false }
        let (this, before) = (period.interval, period.previous.interval)
        let compared = isAll
            ? scope.filter { $0.firstObserved == nil || $0.observed(during: this) || $0.observed(during: before) }
            : scope
        return !compared.isEmpty
            && compared.allSatisfy { $0.fullyObserved(this) && $0.fullyObserved(before) }
    }

    /// What has to be read from the store: this period, and the one before it
    /// only when the two may be compared.
    static func span(of period: OverviewPeriod, apps: [Target], filter: OverviewFilter,
                     now: Date) -> DateInterval {
        guard canCompare(period, scope: filter.scope(of: apps), isAll: filter.isAll, now: now) else {
            return period.interval
        }
        return DateInterval(start: period.previous.interval.start, end: period.interval.end)
    }

    // MARK: - Wording

    /// "Reddit, Wednesday 9:41 PM". Worked out as its row is drawn: a busy year
    /// holds thousands of quotes and shows twenty of them.
    func caption(_ quote: Quote) -> String { "\(quote.app), \(period.stamp(quote.at))" }

    /// The unit a bare number leaves out, for VoiceOver: "1 reach", "12 reaches".
    static func reaches(_ count: Int) -> String { count == 1 ? "1 reach" : "\(count) reaches" }

    /// Who the sentences are about. Names while they still fit in a sentence;
    /// past three, the lit chips above say it better.
    ///
    /// Several of them are "something", and a count of none "anything", as soon
    /// as one is a mirror the person named themself: the home's words
    /// (`DayPhrase.headline`), and its reason.
    private static func subject(_ scope: [Target], names: [String], isAll: Bool, count: Int,
                                calendar: Calendar) -> String {
        guard scope.isEmpty || scope.count > (isAll ? 1 : 3) else {
            return names.formatted(.list(type: .and).locale(calendar.locale ?? .autoupdatingCurrent))
        }
        if scope.contains(where: \.isCustom) { return count > 0 ? "something" : "anything" }
        return isAll || scope.isEmpty ? "your apps" : "these apps"
    }

    /// Only the period we are in wears its name, and only there does "haven't"
    /// belong: this week can still change. Any other period is named by the
    /// stepper or the dates just above, and saying it twice is what
    /// `DayPhrase.headline` already learned not to do.
    private static func headline(count: Int, scope: [Target], names: [String], isAll: Bool,
                                 period: OverviewPeriod, now: Date) -> String {
        let subject = subject(scope, names: names, isAll: isAll, count: count, calendar: period.calendar)
        let current = period.contains(now) ? period.currentPhrase : nil
        let isCurrent = current != nil
        let when = current.map { " \($0)" } ?? ""
        if count > 0 {
            let times = DayPhrase.times(count, after: subject, calendar: period.calendar)
            return "You reached for \(subject) \(times)\(when)."
        }
        // With no windows on record, as for an app added on the Mac, nothing says
        // that nobody was watching.
        if scope.contains(where: { $0.firstObserved == nil || $0.observed(during: period.interval) }) {
            return MirrorName.withFullStop(
                "You \(isCurrent ? "haven't reached" : "didn't reach") for \(subject)\(when)")
        }
        // Nobody was watching, so "you didn't reach" is not ours to say.
        let mirrors = isAll && scope.count != 1 ? "any mirrors"
            : scope.count == 1 ? "a mirror for \(subject)"
            : subject == "anything" ? "these mirrors" : "mirrors for \(subject)"
        let yet = scope.allSatisfy { $0.isBeforeTracking(period.interval) } ? " yet" : ""
        return MirrorName.withFullStop("You \(isCurrent ? "don't" : "didn't") have \(mirrors)\(yet)")
    }

    /// "That's down 20% from 50 the week before."
    ///
    /// The percentage waits for a base of ten. A mirror only ever compares
    /// weeks; this page compares days as well, where 2 becoming 18 came out as
    /// "up 800%", and the two numbers had already said it better.
    private static func comparison(count: Int, before: Int, period: OverviewPeriod) -> String {
        let then = period.previousPhrase
        if count == before { return "That's the same as \(then)." }
        let direction = count < before ? "down" : "up"
        let was = before == 0 ? "none" : before.formatted(period.calendar.numberStyle)
        guard before >= 10, count > 0 else { return "That's \(direction) from \(was) \(then)." }
        let percent = Int((Double(abs(count - before)) / Double(before) * 100).rounded())
        guard percent > 0 else { return "That's about the same as \(then)." }
        return "That's \(direction) \(percent.formatted(period.calendar.numberStyle))% from \(was) \(then)."
    }

    /// "The last bar covers only part of a month."
    ///
    /// Said by its place rather than by its colour, which is paler on white and
    /// dimmer on black, and nothing at all to VoiceOver. A mirror that was removed
    /// and came back can leave one in the middle, and then the number of them has
    /// to do. One with nothing in it is not there to explain.
    ///
    /// Without such a bar, a week still needs a word. Days are numbered on the axis
    /// and months have their initials, and four bars to a month are a puzzle.
    private static func barNote(_ bars: [Bar], unit: OverviewPeriod.Unit) -> String? {
        let partial = bars.indices.filter { bars[$0].isPartial && bars[$0].count > 0 }
        guard !partial.isEmpty else {
            return unit == .week && !bars.isEmpty ? "Each bar is a week." : nil
        }
        let last = bars.count - 1
        let which = partial == [0] ? "The first bar covers"
            : partial == [last] ? "The last bar covers"
            : partial == [0, last] ? "The first and last bars cover"
            : partial.count == 1 ? "One of these bars covers"
            : "\(partial.count) of these bars cover"
        return "\(which) only part of a \(unit.rawValue)."
    }

    /// "2 of these days are blank because the mirror was removed."
    ///
    /// Only for the gap a removal left. The time before a mirror was added is
    /// blank too, and says nothing: we had not met yet, which is not the same as
    /// being sent away (`MirrorView.unobservedNote`).
    private static func blankNote(_ blank: [DateInterval], scope: [Target], isAllBlank: Bool,
                                  noun: String) -> String? {
        let removed = blank
            .map { span in scope.filter { !$0.isBeforeTracking(span) }.map(\.id) }
            .filter { !$0.isEmpty }
        guard !removed.isEmpty else { return nil }
        let why = Set(removed.joined()).count == 1 ? "the mirror was removed" : "the mirrors were removed"
        if removed.count == 1 { return "One of these \(noun)s is blank because \(why)." }
        if isAllBlank { return "These \(noun)s are blank because \(why)." }
        return "\(removed.count) of these \(noun)s are blank because \(why)."
    }
}

// MARK: - Names

extension OverviewPage {
    /// A name can be reused and removed several times. Reserve actual names
    /// before adding suffixes, since somebody may have typed one themselves.
    static func names(of apps: [Target]) -> [UUID: String] {
        let groups = Dictionary(grouping: apps) { MirrorName.key($0.displayName) }
        var taken = Set(groups.keys)
        var names: [UUID: String] = [:]
        for group in groups.values {
            let ordered = group.sorted {
                ($0.trackedSince, $0.id.uuidString) < ($1.trackedSince, $1.id.uuidString)
            }
            var active = 0, removed = 0
            for app in ordered {
                let name = app.displayName
                var label = name
                if group.count > 1 && !app.isTracked {
                    repeat {
                        removed += 1
                        label = removed == 1 ? "\(name) (removed)" : "\(name) (removed \(removed))"
                    } while !taken.insert(MirrorName.key(label)).inserted
                } else if active > 0 {
                    repeat {
                        active += 1
                        label = "\(name) (\(active))"
                    } while !taken.insert(MirrorName.key(label)).inserted
                } else {
                    active = 1
                }
                names[app.id] = label
            }
        }
        return names
    }
}

// MARK: - The days that were watched

/// The days on which at least one of some apps was watched (0077), the day a
/// mirror was added and the day it was removed among them.
///
/// A month's bar with two such days is as short as one that has only just begun.
@MainActor
private struct WatchedDays {
    /// Oldest first, and no two of them touch.
    private var stretches: [DateInterval] = []

    /// Nil when one of the apps has no windows on record: then nothing says on
    /// which days nobody was watching.
    init?(_ apps: [Target], calendar: Calendar) {
        let windows = apps.map(\.periods)
        guard !windows.contains(where: \.isEmpty) else { return nil }
        for window in windows.joined().sorted(by: { $0.start < $1.start }) {
            let start = calendar.startOfDay(for: window.start)
            // Never before its start, even if the phone's clock was set back in between.
            let end = window.end.map { max($0, window.start) }
                .map { calendar.dateInterval(of: .day, for: $0)?.end ?? $0 } ?? .distantFuture
            if let last = stretches.last, start <= last.end {
                stretches[stretches.count - 1].end = max(last.end, end)
            } else {
                stretches.append(DateInterval(start: start, end: end))
            }
        }
    }

    /// What there is of them in `span`: from the first day to the last, and
    /// whether some between are missing. Nil if there are none.
    func part(of span: DateInterval) -> (days: DateInterval, hasGap: Bool)? {
        let inside = stretches.filter { $0.start < span.end && $0.end > span.start }
        guard let first = inside.first, let last = inside.last else { return nil }
        return (DateInterval(start: max(first.start, span.start), end: min(last.end, span.end)),
                inside.count > 1)
    }
}

// MARK: - The axis

extension [OverviewPage.Bar] {
    /// The bar whose number is written above it: the tallest. The rest are read
    /// off the axis.
    ///
    /// The latest of them when several tie. They are the same height, so one
    /// number reads for all of them, and two over neighbouring hours would touch.
    var peak: OverviewPage.Bar? {
        let top = map(\.count).max() ?? 0
        return top > 0 ? last { $0.count == top } : nil
    }

    /// The counts the chart marks up its side, zero first. Whole numbers only,
    /// at most five of them, and never topping out below four: on a quiet day
    /// one reach should look like one reach, not fill the card.
    var countTicks: [Int] {
        let top = Swift.max(4, map(\.count).max() ?? 0)
        let step = [2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000, 5_000]
            .first { $0 * 4 >= top } ?? top
        return Array<Int>(stride(from: 0, to: top + step, by: step))
    }
}
