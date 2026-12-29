import Foundation

/// How the app names a day (0073). One place, because the home's headline, the
/// dot plot's VoiceOver summary and the per-app row detail all speak about the
/// same day and must never disagree about which one it is.
///
/// Written as pure functions over an injected `now` and `calendar`, like
/// `MirrorStats`, so every branch is testable without waiting for Tuesday.
enum DayPhrase {

    /// "today" · "yesterday" · "on August 15".
    ///
    /// **Two relative days, then dates** (Ananta, 2026-08-17). There is no
    /// weekday form: "on Saturday" is only unambiguous inside a week, so it
    /// would be a third rule that expires after six days, and the date it
    /// expires into is just as readable two days back as it is twelve.
    /// Formatting goes through `Date.FormatStyle`, so day and month order
    /// follows the user's locale rather than ours.
    static func when(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        switch daysBack(day, now: now, calendar: calendar) {
        case 0:  return "today"
        case 1:  return "yesterday"
        default: return "on \(dayName(day, now: now, calendar: calendar))"
        }
    }

    /// The bare date, carrying the year only when it is not the current one.
    /// The one place either sentence formats a day, so the display line and the
    /// VoiceOver summary cannot drift apart.
    private static func dayName(_ day: Date, now: Date, calendar: Calendar) -> String {
        let start = calendar.startOfDay(for: day)
        let sameYear = calendar.component(.year, from: start)
                    == calendar.component(.year, from: calendar.startOfDay(for: now))
        let style = calendar.dateStyle.month(.wide).day()
        return start.formatted(sameYear ? style : style.year())
    }

    /// Rounded, because a day on which the clocks change is an hour off. Where
    /// that hour is midnight's the day begins at 01:00, and the calendar counts
    /// none from there to the next one: yesterday was still "Today" (0094).
    private static func daysBack(_ day: Date, now: Date, calendar: Calendar) -> Int {
        let distance = calendar.startOfDay(for: now).timeIntervalSince(calendar.startOfDay(for: day))
        return Int((distance / 86_400).rounded())
    }

    /// The display line on a past day, standing where today's greeting stands
    /// (0073, revised on device): "Yesterday." then straight to "August 15."
    ///
    /// The period is not decoration. It puts this line in the same voice as
    /// "Good evening.", which is the line it replaces, and the two have to look
    /// like the same kind of statement or the header changes register as you
    /// swipe.
    ///
    /// Because this names the day in the loudest type on the screen, the
    /// sentence below it drops the day. Saying "Yesterday." and "…106 times
    /// yesterday" one line apart is the redundancy that killed the first cut.
    static func display(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        "\(title(day, now: now, calendar: calendar))."
    }

    /// The same name standing alone, without the full stop: "Today" ·
    /// "Yesterday" · "August 15". What the Overview's stepper shows (0094).
    static func title(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        switch daysBack(day, now: now, calendar: calendar) {
        case 0:  return "Today"
        case 1:  return "Yesterday"
        default: return dayName(day, now: now, calendar: calendar)
        }
    }

    /// The home's opening sentence for a day.
    ///
    /// Only today wears its day: there the display line above is a greeting,
    /// so the sentence is the only thing that can say when. On any other day
    /// `display` has already named it in 34pt bold, and the sentence is just
    /// the count.
    ///
    /// Past days take the past tense: "you haven't reached today" is a claim
    /// this evening can still falsify, and about last Tuesday it is wrong.
    ///
    /// `onlyApps` is false while a mirror the person named themself is on the
    /// list (0094). The count includes it, and it may be a book.
    static func headline(count: Int, day: Date, onlyApps: Bool = true,
                         now: Date = .now, calendar: Calendar = .current) -> String {
        let today = isToday(day, now: now, calendar: calendar)
        guard count > 0 else {
            let what = onlyApps ? "your apps" : "anything"
            return today ? "You haven't reached for \(what) today"
                         : "You didn't reach for \(what)"
        }
        let what = onlyApps ? "your apps" : "something"
        return today ? "You reached for \(what) \(times(count)) today"
                     : "You reached for \(what) \(times(count))"
    }

    /// "once" / "12 times", so a sentence never reads "1 times".
    ///
    /// `name` is what the count comes straight after. When that ends in a number
    /// the two run together, "GTA 6 2 times", so the count is written in words:
    /// "GTA 6 twice" (0094).
    static func times(_ count: Int, after name: String = "", calendar: Calendar = .current) -> String {
        if count == 1 { return "once" }
        guard name.last?.isNumber == true else { return "\(count.formatted(calendar.numberStyle)) times" }
        return count == 2 ? "twice" : "\(inWords.string(for: count) ?? "\(count)") times"
    }

    /// English, like the sentences it goes into.
    private static let inWords: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en")
        formatter.numberStyle = .spellOut
        return formatter
    }()

    /// "between 9 PM and 12 AM": the three hours from `start`, as a mirror and the
    /// Overview both say them (0094).
    static func peakWindow(from start: Int, calendar: Calendar = .current) -> String {
        "between \(hour(start, calendar: calendar)) and \(hour(start + 3, calendar: calendar))"
    }

    /// An hour of the day on the reader's own clock: "9 PM", or "21". Read off a
    /// date with no clock change in it, so 6 AM is not called 7 AM on the one
    /// morning a year that skipped an hour.
    static func hour(_ hour: Int, calendar: Calendar = .current) -> String {
        let date = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour % 24))
        return (date ?? .distantPast).formatted(calendar.dateStyle.hour())
    }

    /// A tracked app's count in the home's rows. Only today wears the word:
    /// on a past page the day is named directly above the card, and "14 that
    /// day" on every row restates it three times over.
    static func rowDetail(count: Int, day: Date,
                          now: Date = .now, calendar: Calendar = .current) -> String {
        isToday(day, now: now, calendar: calendar) ? "\(count) today" : "\(count)"
    }

    static func isToday(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        calendar.isDate(day, inSameDayAs: now)
    }
}

extension Calendar {
    /// A date format that speaks this calendar's own zone and language (0094).
    /// `.dateTime` reads the device's instead, so a phrase asked about an
    /// injected calendar could name the day before.
    var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale ?? .autoupdatingCurrent, calendar: self, timeZone: timeZone)
    }

    /// And a count, grouped the way this calendar's language does it.
    var numberStyle: IntegerFormatStyle<Int> {
        .number.locale(locale ?? .autoupdatingCurrent)
    }
}
