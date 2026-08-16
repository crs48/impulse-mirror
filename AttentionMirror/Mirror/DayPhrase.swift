import Foundation

/// How the app names a day (0072). One place, because the home's headline, the
/// dot plot's VoiceOver summary and the per-app row detail all speak about the
/// same day and must never disagree about which one it is.
///
/// Written as pure functions over an injected `now` and `calendar`, like
/// `MirrorStats`, so every branch is testable without waiting for Tuesday.
enum DayPhrase {

    /// "today" · "yesterday" · "on Saturday" · "on 15 August".
    ///
    /// The weekday form is deliberately capped at six days back: past that,
    /// "on Saturday" is ambiguous between two Saturdays and the date is the
    /// only honest answer. Formatting goes through `Date.FormatStyle`, so the
    /// day and month order follows the user's locale rather than ours.
    static func when(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let start = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: now)
        let back = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        switch back {
        case 0:
            return "today"
        case 1:
            return "yesterday"
        case 2...6:
            return "on \(start.formatted(.dateTime.weekday(.wide)))"
        default:
            let sameYear = calendar.component(.year, from: start)
                        == calendar.component(.year, from: today)
            return sameYear
                ? "on \(start.formatted(.dateTime.month(.wide).day()))"
                : "on \(start.formatted(.dateTime.month(.wide).day().year()))"
        }
    }

    /// The home's opening sentence for a day. Past days take the past tense:
    /// "you haven't reached today" is a claim that can still be falsified by
    /// this evening, and about last Tuesday it would simply be wrong.
    static func headline(count: Int, day: Date,
                         now: Date = .now, calendar: Calendar = .current) -> String {
        let phrase = when(day, now: now, calendar: calendar)
        guard count > 0 else {
            return phrase == "today"
                ? "You haven't reached for your apps today"
                : "You didn't reach for your apps \(phrase)"
        }
        let times = count == 1 ? "once" : "\(count) times"
        return "You reached for your apps \(times) \(phrase)"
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
