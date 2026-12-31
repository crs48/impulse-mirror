import Foundation

/// How much time one page of the Overview covers (0094).
enum OverviewScale: String, CaseIterable, Identifiable {
    case day, week, month, year
    /// The person's own dates, from one day to another.
    case custom

    var id: Self { self }

    /// The word sentences and button labels are built from: "Previous week",
    /// "the month before".
    var noun: String { rawValue }

    /// The chip.
    var title: String { rawValue.capitalized }
}

/// One page's stretch of the calendar (0094): where it starts and ends, which
/// bars it is made of, and what it is called.
///
/// Every boundary comes from `Calendar.dateInterval(of:for:)` on an injected
/// calendar, never from adding a fixed number of seconds. A week starts on a
/// different day in different places, and twice a year a day is not 24 hours
/// long.
struct OverviewPeriod {
    /// What one bar stands for.
    enum Unit: String {
        case hour, day, week, month

        fileprivate var component: Calendar.Component {
            switch self {
            case .hour:  return .hour
            case .day:   return .day
            case .week:  return .weekOfYear
            case .month: return .month
            }
        }
    }

    let scale: OverviewScale
    /// Half-open, like a `TrackingPeriod`: `end` is the next period's first
    /// moment. (`DateInterval.contains` includes its end; use `contains` here.)
    let interval: DateInterval
    let unit: Unit
    let calendar: Calendar
    /// The stretch each bar stands for, oldest first.
    ///
    /// A day always has 24, so noon keeps its place all year. The hour the
    /// clocks skip in spring is nil: an hour that never happened is not an hour
    /// with nothing in it. The hour that happens twice in autumn is one long
    /// slot, which is how `MirrorStats.byHour` counts it too.
    ///
    /// Chosen dates can fall in the middle of a week or a month. The first and
    /// the last slot are then only the part inside them.
    let slots: [DateInterval?]

    /// The day, week, month or year with this moment in it. `custom` has none of
    /// its own, so it is the thirty days that end here.
    init(_ scale: OverviewScale, containing date: Date, calendar: Calendar = .current) {
        let (component, unit): (Calendar.Component, Unit)
        switch scale {
        case .day:    (component, unit) = (.day, .hour)
        case .week:   (component, unit) = (.weekOfYear, .day)
        case .month:  (component, unit) = (.month, .day)
        case .year:   (component, unit) = (.year, .month)
        case .custom:
            let first = calendar.date(byAdding: .day, value: -29, to: date) ?? date
            self.init(first...date, calendar: calendar)
            return
        }
        self.init(scale, Self.span(of: component, at: date, calendar), unit, calendar)
    }

    /// From one day to another, both included.
    ///
    /// A bar is a day for as long as thirty-one of them fit, then a week, then a
    /// month: past half a year, weeks are too thin to compare.
    init(_ days: ClosedRange<Date>, calendar: Calendar = .current) {
        let interval = DateInterval(start: Self.span(of: .day, at: days.lowerBound, calendar).start,
                                    end: Self.span(of: .day, at: days.upperBound, calendar).end)
        let count = Self.dayCount(interval)
        self.init(.custom, interval, count <= 31 ? .day : count <= 26 * 7 ? .week : .month, calendar)
    }

    private init(_ scale: OverviewScale, _ interval: DateInterval, _ unit: Unit, _ calendar: Calendar) {
        self.scale = scale
        self.interval = interval
        self.unit = unit
        self.calendar = calendar
        slots = unit == .hour ? Self.hours(in: interval, calendar)
                              : Self.spans(of: unit.component, in: interval, calendar)
    }

    private static func span(of component: Calendar.Component, at date: Date,
                             _ calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: component, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
    }

    private static func spans(of component: Calendar.Component, in interval: DateInterval,
                              _ calendar: Calendar) -> [DateInterval] {
        var out: [DateInterval] = []
        var at = interval.start
        while at < interval.end,
              let span = calendar.dateInterval(of: component, for: at), span.end > at {
            let end = min(span.end, interval.end)
            out.append(DateInterval(start: at, end: end))
            at = end
        }
        return out
    }

    private static func hours(in day: DateInterval, _ calendar: Calendar) -> [DateInterval?] {
        var out = [DateInterval?](repeating: nil, count: 24)
        var at = day.start
        while at < day.end {
            let next = min(at.addingTimeInterval(3_600), day.end)
            let hour = calendar.component(.hour, from: at)
            out[hour] = DateInterval(start: out[hour]?.start ?? at, end: next)
            at = next
        }
        return out
    }

    /// Rounded, because a day on which the clocks change is an hour off. Asking
    /// the calendar comes out a day short where that hour is midnight's.
    private static func dayCount(_ interval: DateInterval) -> Int {
        Int((interval.duration / 86_400).rounded())
    }

    private var dayCount: Int { Self.dayCount(interval) }

    // A month's thirty days are looked up again each time either of these is
    // read, so read it once and keep it when there are rows to go through.

    var previous: OverviewPeriod { stepped(-1) }

    var next: OverviewPeriod { stepped(1) }

    /// The period just before or just after. Beside chosen dates that is the
    /// same number of days.
    private func stepped(_ direction: Int) -> OverviewPeriod {
        let lastMoment = interval.end.addingTimeInterval(-1)
        guard scale == .custom else {
            return OverviewPeriod(scale, containing: direction < 0 ? interval.start.addingTimeInterval(-1)
                                                                   : interval.end, calendar: calendar)
        }
        func moved(_ date: Date) -> Date {
            calendar.date(byAdding: .day, value: direction * dayCount, to: date) ?? date
        }
        return OverviewPeriod(moved(interval.start)...moved(lastMoment), calendar: calendar)
    }

    func contains(_ date: Date) -> Bool { date >= interval.start && date < interval.end }

    func isFinished(now: Date) -> Bool { now >= interval.end }

    /// Is this less than the week or the month it lies in? Something cut it
    /// short, or it is the one we are in.
    func isPartial(_ slot: DateInterval, now: Date) -> Bool {
        guard unit == .week || unit == .month else { return false }
        return (slot.start <= now && now < slot.end)
            || slot != Self.span(of: unit.component, at: slot.start, calendar)
    }

    // MARK: Stepping limits

    /// There is nothing ahead of the period we are in.
    func canStepForward(now: Date) -> Bool { isFinished(now: now) }

    /// `earliest` is the first thing on record, a reach or a watched day. Once
    /// it is on screen, further back is a time the app knows nothing about.
    func canStepBack(to earliest: Date?) -> Bool {
        earliest.map { $0 < interval.start } ?? false
    }

    // MARK: Names

    /// What the stepper calls this period: "Today", "Last week", "Dec 7 to 13",
    /// "November", "2025". Two relative names and then dates, the rule
    /// `DayPhrase` set for days (0073), and a year only when it is not this one.
    func title(now: Date) -> String {
        let format = calendar.dateStyle
        switch scale {
        case .day:
            return DayPhrase.title(interval.start, now: now, calendar: calendar)
        case .week:
            if contains(now) { return "This week" }
            if next.contains(now) { return "Last week" }
            return dates(of: interval, now: now)
        case .month:
            let month = format.month(.wide)
            return interval.start.formatted(isThisYear(interval.start, now: now) ? month : month.year())
        case .year:
            return interval.start.formatted(format.year())
        case .custom:
            return dates(of: interval, now: now)
        }
    }

    /// "today", "this week", "in the last 30 days": how a sentence points at the
    /// period we are in. Nil once chosen dates are too far apart to count the
    /// days between them, where the two dates above say it better.
    var currentPhrase: String? {
        switch scale {
        case .day:                return "today"
        case .week, .month, .year: return "this \(scale.noun)"
        case .custom where dayCount == 1: return "today"
        case .custom:             return unit == .day ? "in the last \(dayCount) days" : nil
        }
    }

    /// "the week before", "in the 30 days before": what it is compared with.
    var previousPhrase: String {
        guard scale == .custom else { return "the \(scale.noun) before" }
        return dayCount == 1 ? "the day before"
            : "in the \(dayCount.formatted(calendar.numberStyle)) days before"
    }

    /// "Dec 7 to 13", "Nov 29 to Dec 5", "Dec 28, 2025 to Jan 3", "Dec 7".
    private func dates(of interval: DateInterval, now: Date) -> String {
        let first = interval.start
        let last = interval.end.addingTimeInterval(-1)
        let day = calendar.dateStyle.day()
        let short = calendar.dateStyle.month(.abbreviated).day()
        func dated(_ date: Date) -> String {
            date.formatted(isThisYear(date, now: now) ? short : short.year())
        }
        if calendar.isDate(first, inSameDayAs: last) { return dated(first) }
        guard calendar.isDate(first, equalTo: last, toGranularity: .month) else {
            let sameYear = calendar.isDate(first, equalTo: last, toGranularity: .year)
            return "\(sameYear ? first.formatted(short) : dated(first)) to \(dated(last))"
        }
        // One month, said once, at whichever end the user's locale puts it:
        // "Dec 7 to 13", "7 to 13 Dec".
        if first.formatted(short).hasPrefix(first.formatted(day)) {
            return "\(first.formatted(day)) to \(dated(last))"
        }
        let year = isThisYear(last, now: now) ? "" : ", \(last.formatted(calendar.dateStyle.year()))"
        return "\(first.formatted(short)) to \(last.formatted(day))\(year)"
    }

    private func isThisYear(_ date: Date, now: Date) -> Bool {
        calendar.isDate(date, equalTo: now, toGranularity: .year)
    }

    /// Chosen dates can have a new year between them. Every other period lies in
    /// the one its title says.
    private var spansYears: Bool {
        !calendar.isDate(interval.start, equalTo: interval.end.addingTimeInterval(-1), toGranularity: .year)
    }

    /// The axis: which bars carry a label, and what it says. Every bar where a
    /// label fits under it (a week's days, a year's months by initial), and
    /// evenly spaced ones where it would not.
    var axisLabels: [Int: String] {
        let format = calendar.dateStyle
        switch unit {
        case .hour:
            return [0, 6, 12, 18].reduce(into: [:]) { $0[$1] = DayPhrase.hour($1, calendar: calendar) }
        case .day where slots.count <= 7:
            return labels { _ in format.weekday(.abbreviated) }
        case .day:
            return byDay(every: 7)
        case .week:
            return byMonth(.abbreviated)
        case .month where slots.count <= 18:
            return labels { _ in format.month(.narrow) }
        case .month:
            return byYear
        }
    }

    /// The same axis where those do not fit side by side: by initial too, every
    /// other week, and a long row of months by its years. Nil where they always do.
    var narrowAxisLabels: [Int: String]? {
        switch unit {
        case .day where slots.count <= 7:   return labels { _ in calendar.dateStyle.weekday(.narrow) }
        case .day where scale == .custom:   return byDay(every: 14)
        case .week:                         return byMonth(.narrow)
        case .month where slots.count > 12: return byYear
        default:                            return nil
        }
    }

    /// Days by their number. The stepper names a month, and chosen dates can run
    /// into the next, so there it is said wherever a new one starts: "Nov 17",
    /// "24", "Dec 1".
    private func byDay(every step: Int) -> [Int: String] {
        let format = calendar.dateStyle
        return labels(every: step) { i in
            scale == .custom && isNewMonth(i, after: i - step) ? format.month(.abbreviated).day() : format.day()
        }
    }

    /// Weeks by the month they start in: the first of each, and the first of all
    /// unless the next name would run into it. An eighth of the axis is as wide as
    /// a name gets.
    private func byMonth(_ width: Date.FormatStyle.Symbol.Month) -> [Int: String] {
        let months = slots.indices.filter { isNewMonth($0, after: $0 - 1) }
        let isCrowded = months.dropFirst().first.map { $0 <= slots.count / 8 } ?? false
        return labels { i in
            months.contains(i) && !(i == 0 && isCrowded) ? calendar.dateStyle.month(width) : nil
        }
    }

    /// Every January, by its year.
    private var byYear: [Int: String] {
        labels { i in
            slots[i].map { calendar.component(.month, from: $0.start) == 1 } == true
                ? calendar.dateStyle.year() : nil
        }
    }

    private func labels(every step: Int = 1, _ style: (Int) -> Date.FormatStyle?) -> [Int: String] {
        stride(from: 0, to: slots.count, by: step).reduce(into: [:]) { out, i in
            if let start = slots[i]?.start, let style = style(i) { out[i] = start.formatted(style) }
        }
    }

    private func isNewMonth(_ index: Int, after other: Int) -> Bool {
        guard let start = slots[index]?.start, slots.indices.contains(other),
              let before = slots[other]?.start else { return true }
        return !calendar.isDate(start, equalTo: before, toGranularity: .month)
    }

    /// One bar's full name, for VoiceOver: "9 PM to 10 PM", "Wednesday,
    /// December 9", "Dec 7 to 13", "November". A partial bar is named by the days
    /// that are in it, because only the eye can see that it is drawn faint.
    ///
    /// `watched` is the part of the slot in which somebody was watching. Nil is
    /// all of it.
    func name(ofSlot index: Int, watched: DateInterval? = nil, now: Date) -> String {
        if unit == .hour {
            return "\(DayPhrase.hour(index, calendar: calendar)) to \(DayPhrase.hour(index + 1, calendar: calendar))"
        }
        guard let slot = watched ?? slots[index] else { return "" }
        let format = calendar.dateStyle
        if isPartial(slot, now: now) {
            // Up to today and today included, when it is the one we are in.
            let tomorrow = Self.span(of: .day, at: now, calendar).end
            let end = slot.start < tomorrow ? min(slot.end, tomorrow) : slot.end
            return dates(of: DateInterval(start: slot.start, end: end), now: now)
        }
        switch unit {
        case .month: return slot.start.formatted(spansYears ? format.month(.wide).year() : format.month(.wide))
        case .week:  return dates(of: slot, now: now)
        default:     return slot.start.formatted(format.weekday(.wide).month(.wide).day())
        }
    }

    /// When something in this period happened, leaving out what the title has
    /// already said: "9:41 PM", "Wednesday 9:41 PM", "Dec 9 at 9:41 PM", and with
    /// the year where chosen dates have more than one.
    func stamp(_ date: Date) -> String {
        let time = calendar.dateStyle.hour().minute()
        switch scale {
        case .day:                        return date.formatted(time)
        case .custom where dayCount == 1: return date.formatted(time)
        case .week:                       return date.formatted(time.weekday(.wide))
        case .month, .year, .custom:
            let day = time.month(.abbreviated).day()
            return date.formatted(spansYears ? day.year() : day)
        }
    }
}
