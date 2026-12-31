import Foundation

/// Which apps the Overview is about (0094). Empty means all of them, so "All
/// apps" is not a list that has to be kept up to date as mirrors come and go.
struct OverviewFilter: Hashable {
    private(set) var ids: Set<UUID> = []

    init(_ id: UUID? = nil) { ids = id.map { [$0] } ?? [] }

    init(_ ids: Set<UUID>) { self.ids = ids }

    var isAll: Bool { ids.isEmpty }

    func contains(_ id: UUID) -> Bool { ids.contains(id) }

    /// A chip: several can be on at once, and turning the last one off lands
    /// back on every app.
    mutating func toggle(_ id: UUID) {
        if ids.remove(id) == nil { ids.insert(id) }
    }

    /// A "By app" row: just this app, or every app again when it already is.
    mutating func toggleOnly(_ id: UUID) {
        ids = ids == [id] ? [] : [id]
    }

    mutating func clear() { ids = [] }

    /// Without the ones that are no longer among these, and every app again when
    /// that was all of them.
    func kept(among apps: [Target]) -> OverviewFilter {
        OverviewFilter(ids.intersection(apps.map(\.id)))
    }

    /// The apps this lets through, in the order given.
    func scope(of apps: [Target]) -> [Target] {
        isAll ? apps : apps.filter { ids.contains($0.id) }
    }
}

/// Where the Overview is standing (0094): a scale, a day or two dates, and a set
/// of apps.
///
/// The route into the page and the page's whole state are this one value, so a
/// door can say "the Day scale, on Saturday" or "just Reddit" and nothing has
/// to be translated on arrival.
struct OverviewPlace: Hashable {
    var scale: OverviewScale = .week
    /// A day inside the period on screen, kept when the scale changes so that
    /// zooming from a month to a week and back lands where it started.
    ///
    /// Nil is "now", and is not the same as today's date: a page left open on
    /// this week should still be this week after midnight on Saturday, and one
    /// deliberately opened on a date should stay on it (`DayWindow.selection`
    /// has the same rule for the home).
    var day: Date?
    var filter = OverviewFilter()
    /// The dates of `custom` as they were picked, kept while another scale is on
    /// screen. Nil until then, and a nil `to` is today, for the reason `day` is.
    private(set) var from: Date?
    private(set) var to: Date?

    /// Every day there is something to say about: from the first thing on record
    /// to today.
    static func days(since earliest: Date?, now: Date, calendar: Calendar = .current) -> ClosedRange<Date> {
        let today = calendar.startOfDay(for: now)
        return min(calendar.startOfDay(for: earliest ?? now), today)...today
    }

    /// The first and the last day of `custom`: what was picked, or the last
    /// thirty days, inside the days there are.
    ///
    /// Asked for rather than corrected in place. Other apps have other limits,
    /// and going back to the first ones brings the dates back with them.
    func dates(earliest: Date?, now: Date, calendar: Calendar = .current) -> ClosedRange<Date> {
        let days = Self.days(since: earliest, now: now, calendar: calendar)
        func inside(_ date: Date, _ range: ClosedRange<Date>) -> Date {
            min(max(calendar.startOfDay(for: date), range.lowerBound), range.upperBound)
        }
        let last = inside(to ?? now, days)
        let first = from ?? OverviewPeriod(.custom, containing: now, calendar: calendar).interval.start
        return inside(first, days.lowerBound...last)...last
    }

    /// One of the dates was picked. The other is written down with it, because it
    /// was read off the same screen and should not move after that.
    mutating func pick(from: Date, to: Date, now: Date = .now, calendar: Calendar = .current) {
        self.from = from
        self.to = DayPhrase.isToday(to, now: now, calendar: calendar) ? nil : to
    }

    /// - Parameter earliest: the first thing on record, which only the dates of
    ///   `custom` have to know about.
    func period(now: Date, earliest: Date? = nil, calendar: Calendar = .current) -> OverviewPeriod {
        scale == .custom
            ? OverviewPeriod(dates(earliest: earliest, now: now, calendar: calendar), calendar: calendar)
            : OverviewPeriod(scale, containing: day ?? now, calendar: calendar)
    }

    /// Is this another period than that one, by a step or a scale? Choosing apps
    /// is not, and a picked date is read out by its picker.
    func turnsPage(from other: OverviewPlace) -> Bool {
        scale != other.scale || day != other.day
    }

    /// One period back (-1) or forward (+1), within the limits.
    mutating func step(_ direction: Int, earliest: Date?, now: Date, calendar: Calendar = .current) {
        let here = period(now: now, calendar: calendar)
        guard direction < 0 ? here.canStepBack(to: earliest) : here.canStepForward(now: now) else { return }
        let there = direction < 0 ? here.previous : here.next
        if there.contains(now) {
            day = nil
        } else if let earliest, there.contains(earliest) {
            // The page where the history starts. Standing on its first day
            // rather than on the first of the month means zooming in from here
            // shows something instead of a day before there was anything.
            day = earliest
        } else {
            day = there.interval.start
        }
    }
}

extension OverviewPlace {
    /// A day of the home, opened from its plot to be read in full: the same day,
    /// and the same reaches.
    ///
    /// The home counts the mirrors you have now, and "All apps" here counts the
    /// removed ones as well. On a day that holds some of theirs, the page opens
    /// on the home's apps instead, each one lit in the row, or a plot of 3 would
    /// open a page that says 12. Every app is still one chip away.
    init(opening day: DaySnapshot, mirrors: [UUID], now: Date = .now, calendar: Calendar = .current) {
        // Today is "now" rather than a date, so the page does not turn into
        // yesterday's if it is still open at midnight.
        self.init(scale: .day,
                  day: DayPhrase.isToday(day.day, now: now, calendar: calendar) ? nil : day.day,
                  filter: OverviewFilter(day.omitsRemovedApps ? Set(mirrors) : []))
    }
}
