import SwiftData
import XCTest
@testable import ImpulseMirror

/// The log as a message to an AI assistant (0094). Its numbers come from the same
/// rows as the file's, and these tests hold one against the other: whichever of
/// the two somebody hands over, an assistant has to find the same history in it.
@MainActor
final class AskTextTests: XCTestCase {

    // MARK: - Numbers

    func testTheTablesSayWhatTheFileSays() throws {
        let store = try ExportStore()
        let instagram = store.app(), chess = store.app("Chess", key: "chess")
        store.track(instagram, from: "2026-01-26T09:00:00Z", to: "2026-02-10T18:00:00Z")
        store.track(instagram, from: "2026-02-20T08:00:00Z")
        store.track(chess, from: "2026-02-03T00:00:00Z")
        for day in 0..<30 {
            let time = String(format: "2026-%02d-%02dT%02d:15:00Z", 2 + day / 28, day % 28 + 1, day * 7 % 24)
            store.add(day % 3 == 0 ? chess : instagram, time, day % 4 == 0 ? "a reason" : nil, asked: day % 5 != 0)
        }
        store.add(chess, "2026-02-14T10:00:00Z", "not a reach", surface: .manual)
        let (text, file) = try export(store, now: "2026-03-05T12:00:00Z", zone: "America/New_York")

        XCTAssertTrue(text.contains("\n30 reaches from 2026-01-31 to 2026-03-02. Asked 26 times, answered 8 times.\n"))
        XCTAssertTrue(text.contains("I made this log on 2026-03-05 at 07:00. Times are in the time zone my device was set to then"))
        let apps = try XCTUnwrap(file["apps"] as? [[String: Any]])
            .sorted { $0["reaches"] as! Int > $1["reaches"] as! Int }
        let names = apps.map { $0["app"] as! String }
        XCTAssertEqual(rows(of: "TOTALS", in: text).dropFirst().map { Array($0.prefix(5)) }, apps.map { app in
            [app["app"] as! String] + ["reaches", "asked", "answered", "daysTracked"].map { "\(app[$0] as! Int)" }
        })
        func column(_ index: Int, of title: String) -> [Int] {
            rows(of: title, in: text).dropFirst().map { Int($0[index + 1].filter(\.isNumber)) ?? 0 }
        }
        for (index, app) in apps.enumerated() {
            XCTAssertEqual(column(index, of: "REACHES BY HOUR OF THE DAY"), app["reachesByHour"] as? [Int])
            let weekdays = app["reachesByWeekday"] as! [String: Int]
            XCTAssertEqual(column(index, of: "REACHES BY DAY OF THE WEEK"),
                           ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map { weekdays[$0]! })
            XCTAssertEqual(column(index, of: "REACHES PER WEEK").reduce(0, +), app["reaches"] as? Int)
        }
        for title in ["REACHES PER WEEK", "REACHES BY HOUR OF THE DAY", "REACHES BY DAY OF THE WEEK"] {
            XCTAssertEqual(rows(of: title, in: text).first.map { Array($0.dropFirst()) }, names)
        }
        let months = Dictionary(grouping: try XCTUnwrap(file["months"] as? [[String: Any]])) { $0["month"] as! String }
            .mapValues { $0.reduce(0) { $0 + ($1["reaches"] as! Int) } }
        XCTAssertEqual(rows(of: "REACHES BY HOUR, MONTH BY MONTH", in: text).first, ["Hour"] + months.keys.sorted())
        for (index, month) in months.keys.sorted().enumerated() {
            XCTAssertEqual(column(index, of: "REACHES BY HOUR, MONTH BY MONTH").reduce(0, +), months[month])
        }
    }

    /// The blank an assistant fills in most readily: no reaches that week, or
    /// nobody watching?
    func testAWeekThatWasNotTrackedIsNotAZero() throws {
        let store = try ExportStore()
        let instagram = store.app(), chess = store.app("Chess", key: nil)
        store.track(instagram, from: "2026-03-02T00:00:00Z", to: "2026-03-15T20:00:00Z")
        store.track(instagram, from: "2026-03-25T09:00:00Z")
        store.add(instagram, "2026-03-03T10:00:00Z")
        store.add(instagram, "2026-03-31T10:00:00Z")
        store.add(chess, "2026-03-04T10:00:00Z")
        let text = try export(store, now: "2026-04-01T12:00:00Z").text

        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: text), [
            ["Week of", "Instagram", "Chess"],
            ["2026-03-02", "1", "1"],
            ["2026-03-09", "0*", "?"],
            ["2026-03-16", "-", "?"],
            ["2026-03-23", "0*", "?"],
            ["2026-03-30", "1*", "?"],
        ])
        XCTAssertTrue(text.contains(", ? means it is not known whether the app was tracked, and then a * only marks the week that is not over yet)"))
        XCTAssertTrue(text.contains("\nChess | 1 | 1 | 0 | not known | not known\n"))
    }

    /// Added on the Mac: nobody knows since when, but this week is not over either way.
    func testTheRunningWeekIsMarkedEvenWhenTrackingIsNotKnown() throws {
        let store = try ExportStore()
        let app = store.app("Safari", key: nil)
        store.add(app, "2026-03-03T10:00:00Z")
        store.add(app, "2026-03-10T10:00:00Z")
        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: try export(store, now: "2026-03-11T12:00:00Z").text),
                       [["Week of", "Safari"], ["2026-03-02", "1"], ["2026-03-09", "1*"]])
    }

    /// Months without a reach have no column, and the two at the ends may be
    /// incomplete. Compared by size, they would tell a story that is not true.
    func testTheTableOfHoursSaysWhichMonthsNotToCompare() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-01-20T00:00:00Z")
        for time in ["2026-01-25T10:00:00Z", "2026-03-01T10:00:00Z"] { store.add(app, time) }
        let text = try export(store, now: "2026-03-02T12:00:00Z").text
        XCTAssertEqual(rows(of: "REACHES BY HOUR, MONTH BY MONTH", in: text).first, ["Hour", "2026-01", "2026-03"])
        XCTAssertTrue(text.contains("the first and the newest month may not be complete and a month without a reach is left out"))
    }

    /// Nobody needs a legend for a sign that is not there.
    func testTheUnknownIsOnlyExplainedWhereItAppears() throws {
        let text = try export(diary(days: 3), now: "2026-01-04T12:00:00Z").text
        XCTAssertFalse(text.contains("not known"))
    }

    // MARK: - Length

    /// Three years, with sentences in a script that takes three bytes a letter.
    /// The sums cover all of it; only the older sentences are missing, and the
    /// text says so.
    func testALongLogStaysWithinTheLimitAndSaysWhatIsMissing() throws {
        let store = try diary(days: 1_100, every: 6, words: { "\($0)日目。疲れたので何も考えたくなかった。明日の会議が心配で眠れない。だから少しだけ。" })
        let (text, leftOut) = try message(store, now: "2029-01-05T12:00:00Z")

        XCTAssertLessThanOrEqual(text.utf8.count, AskText.limit)
        XCTAssertGreaterThan(text.utf8.count, AskText.limit * 9 / 10, "room left unused")
        XCTAssertTrue(text.contains("\n184 reaches from 2026-01-01 to 2029-01-03."))
        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: text).count, 1 + 26)
        XCTAssertEqual(rows(of: "REACHES PER MONTH", in: text).count, 1 + 36)
        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: text).last?.first, "2029-01-01", "the newest weeks, not the oldest")
        XCTAssertEqual(rows(of: "REACHES PER MONTH", in: text).last?.first, "2029-01")
        XCTAssertTrue(text.contains("REACHES PER MONTH (the newest 36 months; "))
        XCTAssertTrue(text.contains("REACHES PER WEEK (the newest 26 weeks; "))

        let shown = text.components(separatedBy: "日目。").count - 1
        XCTAssertTrue(text.contains("WHAT I ANSWERED (\(shown) of 184, newest first)\n\(184 - shown) older ones did not fit here. They are counted in the tables above.\n"))
        XCTAssertEqual(leftOut, 184 - shown, "what the drawer says is missing")
        XCTAssertTrue(text.contains("1098日目。"), "the newest sentence is the last to go")
    }

    /// One reach a day since New Year 2026: the newest weeks and months are the
    /// ones shown, in every table.
    func testTheNewestWeeksAndMonthsAreTheOnesShown() throws {
        let text = try export(diary(days: 411), now: "2027-02-15T12:00:00Z").text
        let weeks = rows(of: "REACHES PER WEEK", in: text), months = rows(of: "REACHES PER MONTH", in: text)
        XCTAssertEqual([weeks[1], weeks[26]], [["2026-08-24", "7"], ["2027-02-15", "1*"]])
        XCTAssertEqual([months[1], months[2], months[14]], [["2026-01", "31"], ["2026-02", "28"], ["2027-02", "15*"]])
        XCTAssertEqual(rows(of: "REACHES BY HOUR, MONTH BY MONTH", in: text).first,
                       ["Hour"] + (3...12).map { String(format: "2026-%02d", $0) } + ["2027-01", "2027-02"])
    }

    /// The sentences shown are the newest ones without a hole, and both counts of
    /// missing ones are right.
    func testOnlyTheOldestSentencesAreLeftOut() throws {
        let store = try diary(days: 100, words: { $0 % 7 == 0 ? "\($0) " + String(repeating: "long ", count: 280) : "\($0) short" })
        let app = try XCTUnwrap(store.ctx.fetch(FetchDescriptor<Target>()).first)
        for day in 0..<100 {
            store.add(app, time(day, hour: 21), "\(day) " + String(repeating: "evening ", count: 40), surface: .manual)
        }
        let text = try export(store, now: "2026-04-11T12:00:00Z").text
        for title in ["WHAT I ANSWERED", "OTHER NOTES"] {
            let days = rows(of: title, in: text).compactMap { $0.last.flatMap { Int($0.prefix { $0.isNumber }) } }
            XCTAssertLessThan(days.count, 100, title)
            XCTAssertEqual(days, Array((100 - days.count..<100).reversed()), title)
            // Right under its own heading: the two sections can miss equally many.
            let lines = text.components(separatedBy: "\n").drop { !$0.hasPrefix("\(title) (\(days.count) of 100, newest first") }
            XCTAssertEqual(lines.dropFirst().first?.hasPrefix("\(100 - days.count) older ones did not fit here."), true, title)
        }
    }

    /// Many apps,
    /// each switched on and off dozens of times, and the same long answers, in a
    /// script of three bytes a letter, given for all of them.
    func testManyAppsPeriodsAndLongAnswersStayWithinTheLimit() throws {
        let store = try ExportStore()
        let apps = (0..<20).map { store.app("App \($0)", key: nil) }
        for app in apps {
            for week in 0..<40 {
                store.track(app, from: time(week * 9, hour: 0), to: week < 39 ? time(week * 9 + 5, hour: 0) : nil)
            }
        }
        for index in 0..<500 {
            store.add(apps[index % 20], time(index * 390 / 500),
                      "\(index / 20)" + String(repeating: "疲", count: 210), .typed)
        }
        let text = try export(store, now: "2027-01-31T12:00:00Z").text
        XCTAssertLessThanOrEqual(text.utf8.count, AskText.limit)
        XCTAssertGreaterThan(rows(of: "WHAT I ANSWERED", in: text).count, 5)
        XCTAssertTrue(text.hasSuffix("\n\nEND OF MY LOG\n"))
        XCTAssertTrue(text.contains(" | 28 earlier times, 2026-09-10 to 2026-09-15, "))
    }

    func testRepeatedAnswersWithLongMirrorNamesCannotOverflowTheMessage() throws {
        let store = try ExportStore()
        let apps = (0..<5).map { store.app(String(repeating: "疲", count: 49) + String($0), key: nil) }
        for app in apps { store.track(app, from: time(0, hour: 0)) }
        for i in 0..<125 {
            store.add(apps[i % 5], time(i * 390 / 125),
                      String(i / 5) + String(repeating: "疲", count: 10), .typed, surface: .byHand)
        }
        let (text, leftOut) = try message(store, now: "2027-01-31T12:00:00Z")
        XCTAssertLessThanOrEqual(text.utf8.count, AskText.limit)
        XCTAssertTrue(text.hasSuffix("\n\nEND OF MY LOG\n"))
        XCTAssertTrue(text.contains("125 reaches from"))
        XCTAssertTrue(text.contains("The list of repeated answers did not fit."))
        XCTAssertEqual(rows(of: "WHAT I ANSWERED", in: text).count + leftOut, 125)
    }

    func testWhenNamesAloneExceedTheLimitTheTablesStillCountEveryReach() throws {
        let store = try ExportStore()
        for index in 0..<220 {
            let app = store.app(String(repeating: "書", count: 47) + String(index), key: nil)
            store.add(app, time(0), "reason \(index)", .typed, surface: .byHand)
        }
        let (text, leftOut) = try message(store, now: "2026-01-02T00:00:00Z")
        XCTAssertLessThanOrEqual(text.utf8.count, AskText.limit)
        XCTAssertTrue(text.hasSuffix("\n\nEND OF MY LOG\n"))
        XCTAssertTrue(text.contains("220 reaches on 2026-01-01."))
        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: text), [["Week of", "All mirrors"], ["2025-12-29", "220*"]])
        XCTAssertGreaterThan(leftOut, 0)
        XCTAssertEqual(rows(of: "WHAT I ANSWERED", in: text).count + leftOut, 220)
    }

    func testTheDrawerDisclosesOlderQuotesOutsideTheDatedList() throws {
        let store = try diary(days: 27, words: { day in
            day < 2 ? "Old private answer" : String(day) + String(repeating: "x", count: 1_490)
        })
        let (text, leftOut) = try message(store, now: "2026-01-31T12:00:00Z")
        XCTAssertGreaterThanOrEqual(leftOut, 2)
        XCTAssertFalse(rows(of: "WHAT I ANSWERED", in: text).contains { $0.last == "Old private answer" })
        XCTAssertEqual(rows(of: "ANSWERS THAT CAME UP MORE THAN ONCE", in: text).last?.last, "Old private answer")
        XCTAssertTrue(ExportDataSheet.askNote(leavingOut: leftOut).contains("may still quote older answers"))
    }

    /// Cut by what it costs, not by how many characters it looks like.
    func testOneAnswerOfEmojiDoesNotHideTheOthers() throws {
        let store = try diary(days: 20, words: { $0 == 19 ? String(repeating: "👨‍👩‍👧‍👦", count: 1_500) : "reason \($0)" })
        let text = try export(store, now: "2026-01-21T12:00:00Z").text
        XCTAssertTrue(text.contains("WHAT I ANSWERED (20 of 20, "))
        XCTAssertTrue(text.contains(" | " + String(repeating: "👨‍👩‍👧‍👦", count: 1_500 / 25) + " [shortened]\n"), "and never inside one")
    }

    func testAShortLogHasNoMonthsAndNothingMissing() throws {
        let (text, leftOut) = try message(diary(days: 20), now: "2026-01-21T12:00:00Z")
        XCTAssertEqual(leftOut, 0)
        XCTAssertFalse(text.contains("PER MONTH"))
        XCTAssertFalse(text.contains("did not fit"))
        XCTAssertFalse(text.contains("newest 26"))
    }

    /// An assistant that was given only the start of a long message does not say
    /// so by itself, so the question names a last line to look for.
    func testTheLastLineIsTheOneTheQuestionAsksFor() throws {
        XCTAssertTrue(AskText.question.contains("If its last line is not END OF MY LOG, say that part of it is missing."))
        for store in [try diary(days: 1), try diary(days: 900, words: { "\($0) " + String(repeating: "long story ", count: 30) })] {
            let text = try export(store, now: "2028-07-01T12:00:00Z").text
            XCTAssertTrue(text.hasSuffix("\n\nEND OF MY LOG\n"))
            XCTAssertEqual(text.components(separatedBy: "END OF MY LOG").count, 3, "in the question and at the end")
        }
    }

    /// Answers and notes share the room by date, so many of one cannot hide the other.
    func testNotesDoNotPushOutAnswers() throws {
        let store = try diary(days: 100, words: { "\($0) " + String(repeating: "long story ", count: 30) })
        let app = try XCTUnwrap(store.ctx.fetch(FetchDescriptor<Target>()).first)
        for day in 0..<100 {
            store.add(app, time(day, hour: 21), String(repeating: "evening note ", count: 25), surface: .manual)
        }
        let text = try export(store, now: "2026-04-11T12:00:00Z").text
        let answers = rows(of: "WHAT I ANSWERED", in: text).count, notes = rows(of: "OTHER NOTES", in: text).count
        XCTAssertGreaterThan(answers, 20)
        XCTAssertEqual(answers, notes, accuracy: 2)
    }

    func testManyAppsShareTheLastColumn() throws {
        let store = try ExportStore()
        for index in 0..<14 {
            let app = store.app("App \(index)", key: nil)
            store.track(app, from: "2026-01-01T00:00:00Z", to: index == 13 ? "2026-01-06T00:00:00Z" : nil)
            for hour in index..<15 { store.add(app, time(1, hour: hour)) }
        }
        let text = try export(store, now: "2026-01-12T12:00:00Z").text
        XCTAssertEqual(rows(of: "TOTALS", in: text).count, 1 + 14, "every app keeps its own totals")
        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: text).map { Array($0.suffix(2)) }, [
            ["App 10", "3 more apps"], ["5*", "9*"], ["0", "0*"], ["0*", "0*"],
        ])
        XCTAssertEqual(rows(of: "REACHES PER WEEK", in: text).map(\.first),
                       ["Week of", "2025-12-29", "2026-01-05", "2026-01-12"], "a week is named after its Monday")
        XCTAssertEqual(rows(of: "REACHES BY HOUR OF THE DAY", in: text)[1 + 14].last, "3")
    }

    // MARK: - Sentences

    func testTheSameWordsAreOneAnswer() throws {
        let store = try diary(days: 7, words: {
            ["Bored.", "bored", "BORED!!", "¿Por qué?", "por qué", "something else", "bored to tears"][$0]
        })
        XCTAssertEqual(rows(of: "ANSWERS THAT CAME UP MORE THAN ONCE", in: try export(store, now: "2026-01-08T12:00:00Z").text), [
            ["Times", "for which apps", "answer"],
            ["3", "Instagram: 3", "BORED!!"],
            ["2", "Instagram: 2", "por qué"],
        ])
    }

    /// The drawer asks in one order on the page and in another for whoever tapped
    /// the notification. The same three choices are the same answer.
    func testTheSameChoicesAreOneAnswerInEitherOrder() throws {
        let said = [GuidedScript.standard, GuidedScript.fromNotification].map { script in
            var answers = GuidedAnswers(script: script)
            for question in script {
                answers.choose(question.options.firstIndex { ["No", "Killing time", "Bad"].contains($0.label) }!)
            }
            return answers.sentence(appName: "Dr. Mario")!
        }
        XCTAssertNotEqual(said[0], said[1])
        XCTAssertEqual(rows(of: "ANSWERS THAT CAME UP MORE THAN ONCE",
                            in: try export(diary(days: 6, words: { said[$0 % 2] }), now: "2026-01-07T12:00:00Z").text),
                       [["Times", "for which apps", "answer"], ["6", "Instagram: 6", said[1]]])
    }

    /// A name may end in a number, so the count stands behind a colon. Past five
    /// apps the rest are one sum.
    func testARepeatedAnswerSaysForWhichApps() throws {
        let store = try ExportStore()
        for (index, times) in [3, 1, 2, 1, 1, 1, 2].enumerated() {
            let app = store.app("GTA \(index)", key: nil)
            for hour in 0..<times { store.add(app, time(index, hour: hour), "bored", .typed) }
        }
        XCTAssertEqual(rows(of: "ANSWERS THAT CAME UP MORE THAN ONCE", in: try export(store, now: "2026-01-08T12:00:00Z").text).last,
                       ["11", "GTA 0: 3, GTA 2: 2, GTA 6: 2, GTA 1: 1, GTA 3: 1, 2 more: 2", "bored"])
    }

    /// Every list that is cut says so, and this one looks complete without it.
    func testOnlyTheMostCommonAnswersAreListed() throws {
        func heading(_ different: Int) throws -> (String, Int) {
            let text = try export(diary(days: different * 2, words: { "reason \($0 % different)" }), now: "2026-06-01T12:00:00Z").text
            let line = text.components(separatedBy: "\n").first { $0.hasPrefix("ANSWERS THAT CAME UP") }
            return (try XCTUnwrap(line), rows(of: "ANSWERS THAT CAME UP", in: text).count - 1)
        }
        let counted = "counted over all my answers; the same words count as the same answer)"
        XCTAssertTrue(try heading(25) == ("ANSWERS THAT CAME UP MORE THAN ONCE (\(counted)", 25))
        XCTAssertTrue(try heading(26) == ("ANSWERS THAT CAME UP MORE THAN ONCE (the 25 most common; \(counted)", 25))
    }

    /// An answer that is partly from buttons, and one that was spoken, look like
    /// any other line. Said where it is true, and nowhere else.
    func testHowAnswersWereEnteredIsSaidOnlyWhereItMatters() throws {
        let mixed = "Some answers may mix such a sentence", spoken = "Some answers were spoken"
        for (entry, notes) in [(InputMethod.typed, []), (.buttons, []), (.spoken, [spoken]), (.mixed, [mixed])] {
            let store = try ExportStore()
            store.add(store.app(), time(1), "a reason", .buttons)
            store.add(store.app(), time(2), "another", entry)
            let text = try export(store, now: "2026-01-05T12:00:00Z").text
            XCTAssertEqual([mixed, spoken].filter(text.contains), notes, "\(entry)")
        }
    }

    /// The reader is asked what comes up most, quoted as it stands.
    func testSentencesFromButtonsAreNotCalledMyOwnWords() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-01-01T00:00:00Z")
        store.add(app, time(1), "I opened Instagram on purpose.", .buttons)
        store.add(app, time(2), "I opened Instagram on purpose.", .buttons)
        store.add(app, time(3), "bored", .typed)
        let text = try export(store, now: "2026-01-05T12:00:00Z").text
        XCTAssertEqual(text.components(separatedBy: "I opened Instagram on purpose. (picked from buttons)").count, 1 + 3)
        XCTAssertTrue(text.contains("those are not my own words"))
        XCTAssertTrue(text.contains("| bored\n"))
        XCTAssertFalse(try export(diary(days: 3), now: "2026-01-04T12:00:00Z").text.contains("buttons"))
    }

    /// Every entry is one line, whatever was typed, and a bar in a name is not
    /// the edge of a column.
    func testNothingSomebodyTypedBreaksTheLines() throws {
        let store = try ExportStore()
        let app = store.app("GTA |\nthe  game", key: nil)
        store.track(app, from: "2026-01-01T00:00:00Z")
        store.add(app, time(1), "first\nsecond\n\n  third | fourth")
        store.add(app, time(2), String(repeating: "word ", count: 2_000))
        store.add(app, time(3), "closing\nnote", surface: .closeIntent)
        let text = try export(store, now: "2026-01-05T12:00:00Z").text
        XCTAssertTrue(text.contains("\n2026-01-02 10:00 | GTA / the game | first second third | fourth\n"))
        XCTAssertTrue(text.contains("word word [shortened]\n"))
        XCTAssertTrue(text.contains("\n2026-01-04 10:00 | GTA / the game | closing note (after closing it)\n"))
        XCTAssertLessThan(text.utf8.count, 6_000)
    }

    /// Nothing reports a reach for a book, so a week without one is only a week
    /// nobody tapped the button. Said about the mirrors it is true of, and not at
    /// all where there are none.
    func testReachesLoggedByHandSaySo() throws {
        let store = try ExportStore()
        store.add(store.app(), time(1))
        for (index, name) in ["GTA", "The | TV", "A book", "Sudoku", "Chess set"].enumerated() {
            let mirror = store.app(name, key: nil)
            for hour in index..<5 { store.add(mirror, time(2, hour: hour), surface: .byHand) }
            let text = try export(store, now: "2026-01-05T12:00:00Z").text
            let names = ["GTA", "GTA and The / TV", "GTA, The / TV, and A book",
                         "GTA, The / TV, A book, and 1 more", "GTA, The / TV, A book, and 2 more"][index]
            XCTAssertTrue(text.contains("\n- For \(names) I logged reaches by hand, with a button. Any I did not log are missing.\n\nTOTALS\n"), names)
        }
        XCTAssertFalse(try export(diary(days: 3), now: "2026-01-04T12:00:00Z").text.contains("by hand"))
    }

    // MARK: - The words around it

    func testThereIsNothingToAskAboutWithoutAReach() throws {
        let store = try ExportStore()
        XCTAssertEqual(try export(store, now: "2026-01-05T12:00:00Z").text, "")
        store.add(store.app(), time(1), "only a thought", surface: .manual)
        XCTAssertEqual(try export(store, now: "2026-01-05T12:00:00Z").text, "")
    }

    func testOneOfAnythingReadsAsOne() throws {
        let text = try export(diary(days: 1), now: "2026-01-01T12:00:00Z").text
        XCTAssertTrue(text.contains("\n1 reach on 2026-01-01. Asked once, answered once.\n"))
    }

    /// It is sent as the person's own message, and it leaves the phone: no em
    /// dash (0035), neither coaching nor shaming (0040, 0045), and none of the
    /// names the app keeps for itself.
    func testTheWordsAroundTheLog() throws {
        let text = try export(diary(days: 3), now: "2026-01-04T12:00:00Z").text
        XCTAssertTrue(text.hasPrefix(AskText.question))
        XCTAssertFalse(text.contains(ReviewLint.emDash))
        for phrase in ReviewLint.bannedPhrases + ReviewLint.shameVocabulary {
            XCTAssertFalse(text.lowercased().contains(phrase), phrase)
        }
        for name in ["instagram://", "appIntent", "intercepted", "null", "nil", "Optional"] {
            XCTAssertFalse(text.contains(name), name)
        }
        XCTAssertTrue(text.contains("within \(Int(RetriggerGuard.window)) seconds"))
        XCTAssertTrue(text.contains(ExportWords.whyIWasNotAsked))
        XCTAssertEqual(ExportWords.whyIWasNotAsked,
                       ExportWords.whyNotAsked.replacingOccurrences(of: "they had", with: "I had"),
                       "the file and the text give the same reasons")
    }

    // MARK: - Helpers

    private func export(_ store: ExportStore, now: String, zone: String = "GMT") throws -> (text: String, file: [String: Any]) {
        let (written, file) = try write(store, now: now, zone: zone)
        return (written.ask.text, file)
    }

    private func message(_ store: ExportStore, now: String) throws -> (text: String, leftOut: Int) {
        let ask = try write(store, now: now, zone: "GMT").0.ask
        return (ask.text, ask.leftOut)
    }

    private func write(_ store: ExportStore, now: String, zone: String) throws -> (ReflectionsExport.Written, [String: Any]) {
        try store.ctx.save()
        let written = try XCTUnwrap(ReflectionsExport.write(
            ctx: ModelContext(store.ctx.container),
            now: try XCTUnwrap(ISO8601DateFormatter().date(from: now)),
            timeZone: try XCTUnwrap(TimeZone(identifier: zone))))
        defer { ReflectionsExport.cleanup() }
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: written.url))
        return (written, try XCTUnwrap(json as? [String: Any]))
    }

    /// An answered reach at ten o'clock, every day or every few, from the first of January 2026.
    private func diary(days: Int, every step: Int = 1,
                       words: (Int) -> String = { "reason \($0)" }) throws -> ExportStore {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-01-01T00:00:00Z")
        for day in stride(from: 0, to: days, by: step) { store.add(app, time(day), words(day), .typed) }
        return store
    }

    private func time(_ day: Int, hour: Int = 10) -> String {
        let start = ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z")!
        return ISO8601DateFormatter().string(from: start.addingTimeInterval(Double(day * 24 + hour) * 3600))
    }

    /// The lines under a heading, cut at the bars.
    private func rows(of title: String, in text: String) -> [[String]] {
        text.components(separatedBy: "\n").drop { !$0.hasPrefix(title) }.dropFirst()
            .prefix { !$0.isEmpty }.map { $0.components(separatedBy: " | ") }.filter { $0.count > 1 }
    }
}
