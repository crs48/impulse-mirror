import XCTest
import SwiftData
@testable import ImpulseMirror

/// What the export promises whoever opens it (0094): the file explains itself,
/// its numbers agree with the list they are added up from, and nothing the user
/// wrote is missing or counted as something it is not.
///
/// Every file written here goes through `assertAddsUp`, so each test also checks
/// the sums for the history it made up. Times are spelled out with their
/// distance from UTC and every export names its time zone, so the suite says the
/// same thing in Berlin, Auckland and on a hosted runner (0093 review).
@MainActor
final class ReflectionsExportTests: XCTestCase {

    // MARK: - The file as a whole

    /// An assistant may read only the start of a long file, so what explains it
    /// and what sums it up come first. The order is written by hand, which is
    /// why every object in the file is checked: a forgotten key fails nothing
    /// else.
    func testEveryObjectHasExactlyTheseKeysInThisOrder() throws {
        let file = try export(everything(), now: "2026-03-08T12:00:00Z")
        let three = ["reaches", "asked", "answered"]
        let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let expected: [String: Set<[String]>] = [
            "": [["aboutThisFile", "schemaVersion", "exportedAt", "timeZone", "totals",
                  "apps", "months", "days", "reaches", "otherNotes"]],
            "aboutThisFile": [["whatThisIs", "notRecorded", "reaches", "question", "reflection",
                               "recorded", "counts", "tracked", "days", "times", "otherNotes",
                               "appId", "schemaVersion"]],
            "totals": [three + ["firstReach", "lastReach", "otherNotes",
                                "reachesByHour", "reachesByWeekday"]],
            "totals.reachesByWeekday": [weekdays],
            "apps": [["app", "appId"] + three + ["daysTracked", "tracked",
                                                 "reachesByHour", "reachesByWeekday"]],
            "apps.tracked": [["from", "to"]],
            "apps.reachesByWeekday": [weekdays],
            "months": [["month", "app"] + three + ["daysTracked"]],
            "days": [["date", "app"] + three + ["trackedAllDay"]],
            "reaches": [["time", "app", "question", "reflection", "reflectionEntry", "recorded"]],
            "otherNotes": [["time", "app", "kind", "reflection", "reflectionEntry"]],
        ]
        XCTAssertEqual(keyOrders(in: file.text), expected)
        XCTAssertEqual(file.json["schemaVersion"] as? Int, 9)
    }

    /// One entry can be read, searched for or cut out by its line, and the file
    /// is half the size of a pretty-printed one.
    func testEveryEntryOfAListHasALineOfItsOwn() throws {
        let file = try export(everything(), now: "2026-03-08T12:00:00Z")
        let lines = file.text.split(separator: "\n").filter { $0.hasPrefix("{\"") }
        let entries = ["apps", "months", "days", "reaches", "otherNotes"]
            .reduce(0) { $0 + file.list($1).count }
        XCTAssertEqual(lines.count, entries)
        for line in lines {
            let entry = Data((line.last == "," ? line.dropLast() : line).utf8)
            XCTAssertNoThrow(try JSONSerialization.jsonObject(with: entry), "\(line)")
        }
    }

    /// The rule the format rests on: no word stands as a value, and no key a
    /// stranger would have to guess at, without its explanation at the top. The
    /// words are read out of a real file, so one written past `ExportWords` is
    /// caught too.
    func testEveryWordInTheFileIsExplainedAtTheTop() throws {
        let file = try export(everything(), now: "2026-03-08T12:00:00Z")
        let notes = file.notes.values.joined(separator: " ")

        var words: Set<String> = []
        for entry in file.list("reaches") + file.list("otherNotes") {
            for key in ["question", "reflectionEntry", "recorded", "kind"] {
                if let word = entry[key] as? String { words.insert(word) }
            }
        }
        XCTAssertEqual(words, ["answered", "not answered", "not asked",
                               "typed", "spoken", "picked from buttons", "mixed", "unknown",
                               "automatically", "by hand", "journal", "after closing"],
                       "the history this test uses must hold every word that can be written")
        for word in words {
            XCTAssertTrue(notes.contains(". \(word): "), "\"\(word)\" is not explained")
        }

        let plainEnglish: Set = ["aboutThisFile", "exportedAt", "timeZone", "firstReach", "lastReach",
                                 "app", "month", "date", "time", "from", "kind", "reachesByWeekday",
                                 "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let keys = keyOrders(in: file.text).filter { $0.key != "aboutThisFile" }
            .values.flatMap { $0 }.flatMap { $0 }
        for key in Set(keys).subtracting(plainEnglish) {
            XCTAssertTrue(file.notes[key] != nil || notes.contains(wholeWord: key),
                          "\"\(key)\" is not explained")
        }

        XCTAssertTrue(notes.contains("within \(Int(RetriggerGuard.window)) seconds"))
    }

    /// The notes describe. An assistant rightly distrusts orders it finds inside
    /// a file, and the mock-up's readers said so.
    func testTheNotesGiveNoOrdersAndKeepTheHouseRules() {
        for (key, note) in ExportWords.about {
            for order in ["you", "your", "please", "tell", "should", "must", "do not", "don't",
                          "make sure", "remember", "ignore", "note that"] {
                XCTAssertFalse(note.contains(wholeWord: order), "\(key) says \"\(order)\"")
            }
            assertHouseRules(note)
        }
    }

    /// Byte for byte, whichever way the store hands its rows over: two reaches
    /// can share an instant, and two apps a name.
    func testTheSameDataGivesTheSameFile() throws {
        let ids = (0..<8).map { _ in UUID() }
        func file(_ order: [Int]) throws -> String {
            let store = try ExportStore()
            for i in order {
                let app = store.app("Chess", key: "chess\(i)", since: "2026-03-01T09:00:00Z")
                app.id = ids[i]
                if i % 2 == 0 { store.track(app, from: "2026-03-01T09:00:00Z") }
                store.add(app, "2026-03-02T09:00:00Z", "same moment").id = ids[i]
            }
            return try export(store, now: "2026-03-04T12:00:00Z").text
        }
        XCTAssertEqual(try file(Array(0..<8)), try file((0..<8).reversed()))
    }

    /// Still a whole file, with zeros and nulls rather than holes.
    func testAnEmptyStoreGivesAValidFile() throws {
        let file = try export(ExportStore(), now: "2026-03-01T12:00:00Z")
        for list in ["apps", "months", "days", "reaches", "otherNotes"] {
            XCTAssertEqual((file.json[list] as? [Any])?.count, 0, list)
        }
        XCTAssertEqual(file.totals["reaches"] as? Int, 0)
        XCTAssertTrue(file.totals["firstReach"] is NSNull)
        XCTAssertTrue(file.totals["lastReach"] is NSNull)
        XCTAssertEqual(file.written.rows, 0)
        XCTAssertNil(file.written.earliest)
        XCTAssertNil(file.written.latest)
    }

    // MARK: - What a line says

    /// "Not asked" and "not answered" are different facts: schema 8 blurred
    /// them, and a reader got the answer rate wrong (0094). Words are an answer
    /// even when no question was shown for them, and blanks are not words.
    func testWhatHappenedToTheQuestion() throws {
        let store = try ExportStore()
        let app = store.app()
        store.add(app, "2026-03-02T09:00:00Z", "wanted a break", .typed)
        store.add(app, "2026-03-02T10:00:00Z")
        store.add(app, "2026-03-02T11:00:00Z", asked: false)
        store.add(app, "2026-03-02T12:00:00Z", "added later", .typed, asked: false)
        store.add(app, "2026-03-02T13:00:00Z", "  \n ", .typed)

        let file = try export(store, now: "2026-03-03T12:00:00Z")
        let reaches = file.list("reaches").reversed()
        XCTAssertEqual(reaches.map { $0["question"] as? String },
                       ["answered", "not answered", "not asked", "answered", "not answered"])
        XCTAssertEqual(reaches.map { $0["reflection"] as? String },
                       ["wanted a break", nil, nil, "added later", nil])
        XCTAssertEqual(reaches.map { $0["reflectionEntry"] as? String },
                       ["typed", nil, nil, "typed", nil])
        XCTAssertEqual(file.totals["reaches"] as? Int, 5)
        XCTAssertEqual(file.totals["asked"] as? Int, 4)
        XCTAssertEqual(file.totals["answered"] as? Int, 2)
    }

    /// "Unknown" covers a row that does not say and one that says something
    /// this build has never heard of.
    func testHowTheWordsWereEntered() throws {
        let store = try ExportStore()
        let app = store.app()
        store.add(app, "2026-03-02T09:00:00Z", "a", .typed)
        store.add(app, "2026-03-02T10:00:00Z", "b", .spoken)
        store.add(app, "2026-03-02T11:00:00Z", "c", .buttons)
        store.add(app, "2026-03-02T12:00:00Z", "d", .mixed)
        store.add(app, "2026-03-02T13:00:00Z", "e")
        store.add(app, "2026-03-02T14:00:00Z", "f").inputMethod = "telepathy"

        let reaches = try export(store, now: "2026-03-03T12:00:00Z").list("reaches").reversed()
        XCTAssertEqual(reaches.map { $0["reflectionEntry"] as? String },
                       ["typed", "spoken", "picked from buttons", "mixed", "unknown", "unknown"])
    }

    /// `ExportWords` only names a row. Whether it is a reach is the app's one
    /// counting rule (`MirrorStats.uncounted`), and the name has to fit the list
    /// that rule puts it in.
    func testEverySurfaceHasAWordForTheListItGoesTo() {
        for surface in Surface.allCases {
            let word = ExportWords.origin(of: surface)
            if [.preview, .demoSeed].contains(surface) {
                XCTAssertNil(word, "\(surface) is not the user's data")
            } else if MirrorStats.uncounted.contains(surface.rawValue) {
                XCTAssertTrue([ExportWords.journal, ExportWords.afterClosing].contains(word), "\(surface)")
            } else {
                XCTAssertTrue([ExportWords.automatically, ExportWords.byHand].contains(word), "\(surface)")
            }
        }
    }

    /// The DEBUG fabrications are the only surfaces withheld. A row from one this
    /// build does not know is in the file, because the mirror counts it.
    func testOnlyTheFabricationsAreWithheld() throws {
        let store = try ExportStore()
        let app = store.app()
        store.add(app, "2026-03-02T09:00:00Z", "seeded", surface: .demoSeed)
        store.add(app, "2026-03-02T10:00:00Z", surface: .preview)
        store.add(app, "2026-03-02T11:00:00Z", "the real one")
        store.add(app, "2026-03-02T12:00:00Z").surface = "fromALaterVersion"

        let file = try export(store, now: "2026-03-03T12:00:00Z")
        XCTAssertEqual(file.list("reaches").map { $0["reflection"] as? String }, [nil, "the real one"])
        XCTAssertEqual(file.list("reaches").map { $0["recorded"] as? String },
                       ["automatically", "automatically"])
        XCTAssertFalse(file.text.contains("seeded"))
    }

    /// The lines are put together by hand, so this is what says that no word
    /// ever is.
    func testWordsComeOutAsTheyWentIn() throws {
        let words = ["she said \"open it\" and I did", "C:\\temp\\new \\u0041 \\",
                     "one\ntwo\r\nthree\tfour", "tired 😮‍💨 of this 👨‍👩‍👧‍👦", "אני עייף, و انا ايضا",
                     "before\u{2028}after\u{2029}end", "escape \u{1B} bell \u{7}", "https://example.com/</script>",
                     "\u{301}starts with an accent", "{\"app\": \"X\"},", "null"]
        let store = try ExportStore()
        let app = store.app("The \"Best\" App \\ 🎲")
        for (i, text) in words.enumerated() {
            store.add(app, "2026-03-02T10:00:\(String(format: "%02d", i))Z", text, .typed)
        }
        let file = try export(store, now: "2026-03-03T12:00:00Z")
        XCTAssertEqual(file.list("reaches").reversed().map { $0["reflection"] as? String }, words)
        XCTAssertEqual(file.list("apps").map { $0["app"] as? String }, ["The \"Best\" App \\ 🎲"])
        XCTAssertEqual(file.text.split(separator: "\n").filter { $0.hasPrefix("{\"time\"") }.count,
                       words.count, "still one line each")
    }

    /// `app` is all a line says about whose it is, so it has to mean one app.
    /// Whichever was added later gets the number, everywhere, and nobody is
    /// given a name another app really has, whether that one came before or
    /// after (0094 review).
    func testTwoAppsWithOneNameAreToldApart() throws {
        for since in ["2026-03-02T10:00:00Z", "2026-03-04T08:00:00Z"] {
            let store = try ExportStore()
            let later = store.app("Chess", key: nil, since: "2026-03-03T10:00:00Z")
            let named = store.app("Chess (2)", key: "its real name", since: since)
            let first = store.app("Chess", key: "chess", since: "2026-03-01T10:00:00Z")
            store.track(first, from: "2026-03-01T10:00:00Z")
            store.track(later, from: "2026-03-03T10:00:00Z")
            store.add(first, "2026-03-04T09:00:00Z")
            store.add(named, "2026-03-04T10:00:00Z")
            store.add(later, "2026-03-04T11:00:00Z")
            store.add(later, "2026-03-04T12:00:00Z")
            store.add(later, "2026-03-04T13:00:00Z", "a note", surface: .manual)

            let file = try export(store, now: "2026-03-05T12:00:00Z")
            XCTAssertEqual(file.list("apps").map { $0["app"] as? String }, ["Chess", "Chess (2)", "Chess (3)"])
            XCTAssertEqual(file.list("apps").map { $0["reaches"] as? Int }, [1, 1, 2])
            XCTAssertEqual(file.list("apps").map { $0["appId"] as? String }, ["chess", "its real name", nil])
            XCTAssertEqual(file.list("months").map { $0["app"] as? String }, ["Chess", "Chess (2)", "Chess (3)"])
            XCTAssertEqual(Set(file.list("days").map { $0["app"] as? String }), ["Chess", "Chess (3)"])
            XCTAssertEqual(file.list("otherNotes").map { $0["app"] as? String }, ["Chess (3)"])
        }
    }

    /// The frozen key first (0091), so a renamed app is still the same one, then
    /// whatever else names the app outside this file. An empty text is no name.
    func testAppIdIsTheFrozenKeyOrTheAddress() throws {
        let store = try ExportStore()
        for (name, key, scheme, bundle) in [("A", "instagram", "instagram://", "com.burbn.instagram"),
                                            ("B", nil, "chess://", "com.chess.iphone"),
                                            ("C", "", "", "com.apple.mobilesafari"),
                                            ("D", nil, "", ""), ("E", nil, "", nil)]
            as [(String, String?, String, String?)] {
            let app = store.app(name, key: key)
            app.urlScheme = scheme
            app.bundleIdentifier = bundle
            store.add(app, "2026-03-02T10:00:00Z")
        }
        let site = WebTarget(host: "www.reddit.com", displayName: "F")
        store.ctx.insert(site)
        store.add(nil, "2026-03-02T10:00:00Z", surface: .safariExt).webTarget = site

        let apps = try export(store, now: "2026-03-03T12:00:00Z").list("apps")
        XCTAssertEqual(apps.map { $0["app"] as? String }, ["A", "B", "C", "D", "E", "F"])
        XCTAssertEqual(apps.map { $0["appId"] as? String },
                       ["instagram", "chess://", "com.apple.mobilesafari", nil, nil, "reddit.com"])
    }

    /// A row that lost its app is still the user's.
    func testAReachWithoutAnAppIsKept() throws {
        let store = try ExportStore()
        store.add(nil, "2026-03-02T10:00:00Z", "whose was this?")
        let file = try export(store, now: "2026-03-03T12:00:00Z")
        XCTAssertEqual(file.list("reaches").map { $0["app"] as? String }, ["Unknown app"])
        XCTAssertEqual(file.list("apps").map { $0["app"] as? String }, ["Unknown app"])
    }

    // MARK: - What is counted

    /// A journal entry is no reach, and the visit a session note is about was
    /// counted when it began. Both are the user's words, so both are kept, and so
    /// is the session question that was left blank. A journal entry without words
    /// was closed without writing or deleted: the journal does not show it, so the
    /// file has neither the line nor the count (0094 review).
    func testNotesAreKeptAndCountedNowhere() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-03-01T00:00:00Z")
        store.add(app, "2026-03-02T09:00:00Z")
        store.add(app, "2026-03-02T10:00:00Z", "just writing", .typed, surface: .manual)
        store.add(app, "2026-03-02T11:00:00Z", "stayed longer than I meant to", .buttons, surface: .closeIntent)
        store.add(app, "2026-03-02T12:00:00Z", surface: .closeIntent)
        // Someone who has only ever written notes: in the file, but not an app
        // with anything to count.
        store.add(store.app("Reddit", key: "reddit"), "2026-03-02T13:00:00Z", "a thought", .typed, surface: .manual)
        store.add(app, "2026-03-02T14:00:00Z", surface: .manual)
        store.add(app, "2026-03-02T15:00:00Z", " \n", .typed, surface: .manual)

        let file = try export(store, now: "2026-03-03T12:00:00Z")
        XCTAssertEqual(file.list("reaches").count, 1)
        XCTAssertEqual(file.totals["reaches"] as? Int, 1)
        XCTAssertEqual(file.totals["answered"] as? Int, 0)
        XCTAssertEqual(file.totals["otherNotes"] as? Int, 4)
        XCTAssertEqual(file.list("apps").map { $0["app"] as? String }, ["Instagram"])
        XCTAssertEqual(file.list("otherNotes").map { $0["kind"] as? String },
                       ["journal", "after closing", "after closing", "journal"])
        XCTAssertEqual(file.list("otherNotes").map { $0["reflection"] as? String },
                       ["a thought", nil, "stayed longer than I meant to", "just writing"])
        XCTAssertEqual(file.list("otherNotes").map { $0["reflectionEntry"] as? String },
                       ["typed", nil, "picked from buttons", "typed"])
    }

    /// The difference the days exist for (0093): watched and quiet is a 0, not
    /// watched is no line at all, before tracking, in a removal gap and
    /// tomorrow. A day it was only partly tracked says so, and so does the day
    /// of the export, or it would read as a dip.
    func testAQuietDayIsAZeroAndAnUnwatchedOneIsAbsent() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-03-01T12:00:00Z", to: "2026-03-04T12:00:00Z")
        store.track(app, from: "2026-03-08T00:00:00Z")
        store.add(app, "2026-03-03T10:00:00Z")

        let file = try export(store, now: "2026-03-10T06:00:00Z")
        XCTAssertEqual(file.days(of: "Instagram"),
                       ["2026-03-01 0 partly", "2026-03-02 0", "2026-03-03 1", "2026-03-04 0 partly",
                        "2026-03-08 0", "2026-03-09 0", "2026-03-10 0 partly"])

        let tracked = try XCTUnwrap(file.list("apps").first?["tracked"] as? [[String: Any]])
        XCTAssertEqual(tracked.map { $0["from"] as? String },
                       ["2026-03-01T12:00:00+00:00", "2026-03-08T00:00:00+00:00"])
        XCTAssertEqual(tracked.map { $0["to"] as? String }, ["2026-03-04T12:00:00+00:00", nil])
        XCTAssertTrue(tracked.last?["to"] is NSNull, "still open is written out")
    }

    /// An app is tracked from the moment it is added, whether or not its
    /// automation is ever set up, and nothing on the device can say which (0077).
    /// It reads as a row of quiet days, so the note about the days has to say
    /// what else a 0 can mean.
    func testAnAppThatWasNeverSetUpReadsZeroAndTheNoteSaysSo() throws {
        let store = try ExportStore()
        store.track(store.app(), from: "2026-03-01T00:00:00Z")
        let file = try export(store, now: "2026-03-03T12:00:00Z")
        XCTAssertEqual(file.days(of: "Instagram"), ["2026-03-01 0", "2026-03-02 0", "2026-03-03 0 partly"])
        let note = try XCTUnwrap(file.notes["days"])
        XCTAssertTrue(note.contains("A 0 means no reach was recorded"), note)
        XCTAssertTrue(note.contains("automation in Shortcuts was never set up"), note)
    }

    /// The first grid gave such a day two lines, each with all of its reaches
    /// (0093 review). It stays partly tracked: nobody was watching in between.
    func testARemovalAndAReturnOnOneDayGiveOneLine() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-03-03T09:00:00Z", to: "2026-03-04T10:00:00Z")
        store.track(app, from: "2026-03-04T14:00:00Z")
        store.add(app, "2026-03-04T15:00:00Z", "one on the 4th", .typed)

        let file = try export(store, now: "2026-03-05T12:00:00Z")
        XCTAssertEqual(file.days(of: "Instagram"),
                       ["2026-03-03 0 partly", "2026-03-04 1 partly", "2026-03-05 0 partly"])
        XCTAssertEqual((file.list("apps").first?["tracked"] as? [Any])?.count, 2,
                       "a removal and a return are still two periods")
    }

    /// The other direction: periods that touch leave no gap.
    func testTouchingPeriodsCoverTheWholeDay() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-03-01T00:00:00Z", to: "2026-03-02T10:00:00Z")
        store.track(app, from: "2026-03-02T10:00:00Z")
        XCTAssertEqual(try export(store, now: "2026-03-03T12:00:00Z").days(of: "Instagram"),
                       ["2026-03-01 0", "2026-03-02 0", "2026-03-03 0 partly"])
    }

    /// An app added a moment ago was tracked today, if only for no time at all,
    /// so `daysTracked` is never a 0 someone divides by.
    func testAnAppAddedJustNowIsTrackedToday() throws {
        let store = try ExportStore()
        store.track(store.app(), from: "2026-03-10T06:00:00Z")
        let file = try export(store, now: "2026-03-10T06:00:00Z")
        XCTAssertEqual(file.days(of: "Instagram"), ["2026-03-10 0 partly"])
        XCTAssertEqual(file.list("apps").map { $0["daysTracked"] as? Int }, [1])
    }

    /// An app added on the Mac can have no periods. Its reaches count like any
    /// other, but nothing is made up about the days: null, not a guess. An app
    /// with neither periods nor reaches has nothing to say.
    func testAnAppWithoutTrackingPeriodsHasMonthsButNoDays() throws {
        let store = try ExportStore()
        let known = store.app()
        store.track(known, from: "2026-03-30T00:00:00Z")
        store.add(known, "2026-03-31T10:00:00Z")
        let unknown = store.app("Reddit", key: "reddit")
        store.add(unknown, "2026-03-31T11:00:00Z", "wanted a break", .typed)
        store.add(unknown, "2026-04-01T11:00:00Z", asked: false)
        _ = store.app("Never Used", key: nil)

        let file = try export(store, now: "2026-04-02T12:00:00Z")
        XCTAssertEqual(file.list("apps").map { $0["app"] as? String }, ["Instagram", "Reddit"])
        let reddit = try XCTUnwrap(file.list("apps").last)
        XCTAssertTrue(reddit["daysTracked"] is NSNull)
        XCTAssertTrue(reddit["tracked"] is NSNull)
        XCTAssertEqual(file.list("months").map { "\($0["month"] ?? "") \($0["app"] ?? "")" },
                       ["2026-03 Instagram", "2026-03 Reddit", "2026-04 Instagram", "2026-04 Reddit"])
        XCTAssertEqual(file.list("months").map { $0["daysTracked"] as? Int }, [2, nil, 2, nil])
        XCTAssertEqual(file.days(of: "Reddit"), [])
    }

    /// A reach proves that its day was tracked (0077), whatever the periods say.
    /// Without a line for it the days would not add up.
    func testAReachOutsideEveryPeriodStillHasItsDay() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-03-05T00:00:00Z")
        store.add(app, "2026-03-02T10:00:00Z")
        XCTAssertEqual(try export(store, now: "2026-03-06T12:00:00Z").days(of: "Instagram"),
                       ["2026-03-02 1 partly", "2026-03-05 0", "2026-03-06 0 partly"])
    }

    // MARK: - Time

    /// The same clock time twice on the night in autumn, an hour that does not
    /// exist in spring, and both days whole: 23 and 25 hours long.
    func testTimesAreRightOnBothSidesOfAClockChange() throws {
        let times = ["2026-03-08T01:30:00-08:00", "2026-03-08T03:30:00-07:00",
                     "2026-11-01T01:30:00-07:00", "2026-11-01T01:30:00-08:00"]
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-03-07T00:00:00-08:00")
        for time in times { store.add(app, time) }

        let file = try export(store, now: "2026-11-02T12:00:00-08:00", zone: "America/Los_Angeles")
        XCTAssertEqual(file.json["timeZone"] as? String, "America/Los_Angeles")
        XCTAssertEqual(file.json["exportedAt"] as? String, "2026-11-02T12:00:00-08:00")
        XCTAssertEqual(file.list("reaches").reversed().map { $0["time"] as? String }, times)
        XCTAssertEqual(file.totals["firstReach"] as? String, times.first)
        XCTAssertEqual(file.totals["lastReach"] as? String, times.last)

        let days = file.days(of: "Instagram")
        XCTAssertEqual(days.count, 241, "March 7 to November 2, every day once")
        XCTAssertEqual(days.filter { !$0.hasSuffix(" 0") },
                       ["2026-03-08 2", "2026-11-01 2", "2026-11-02 0 partly"])
    }

    /// In Cairo the clocks change at midnight, so April 24, 2026 begins at
    /// 01:00. The days after it begin at 00:00 again; schema 8 went on from
    /// 01:00 and lost the first hour of each to the day before.
    func testADayCanBeginAtOneOClock() throws {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-04-23T00:00:00+02:00")
        store.add(app, "2026-04-24T01:10:00+03:00")
        store.add(app, "2026-04-26T00:20:00+03:00")
        XCTAssertEqual(try export(store, now: "2026-04-26T00:30:00+03:00", zone: "Africa/Cairo")
                        .days(of: "Instagram"),
                       ["2026-04-23 0", "2026-04-24 1", "2026-04-25 0", "2026-04-26 1 partly"])
    }

    /// "Z" reads as "this is not local time", so a distance of none is written
    /// as one too.
    func testEveryTimeEndsInItsDistanceFromUTC() throws {
        let store = try ExportStore()
        store.add(store.app(), "2026-03-02T10:00:00Z")
        for (zone, time) in [("GMT", "2026-03-02T10:00:00+00:00"),
                             ("Europe/London", "2026-03-02T10:00:00+00:00"),
                             ("Asia/Kathmandu", "2026-03-02T15:45:00+05:45"),
                             ("America/St_Johns", "2026-03-02T06:30:00-03:30")] {
            let file = try export(store, now: "2026-03-03T12:00:00Z", zone: zone)
            XCTAssertEqual(file.list("reaches").map { $0["time"] as? String }, [time], zone)
        }
    }

    /// By the clock and the calendar of the export's time zone: at half past
    /// eleven on a Sunday night in Los Angeles it is Monday morning in UTC.
    func testHoursAndWeekdaysAreTheOnesTheTimesShow() throws {
        let store = try ExportStore()
        let app = store.app()
        store.add(app, "2026-12-20T23:30:00-08:00")
        store.add(app, "2026-12-21T00:10:00-08:00")
        store.add(app, "2026-12-21T00:20:00-08:00")
        let file = try export(store, now: "2026-12-21T12:00:00-08:00", zone: "America/Los_Angeles")
        for counted in [file.totals, try XCTUnwrap(file.list("apps").first)] {
            XCTAssertEqual(counted["reachesByHour"] as? [Int], [2] + Array(repeating: 0, count: 22) + [1])
            XCTAssertEqual(counted["reachesByWeekday"] as? [String: Int],
                           ["Mon": 2, "Tue": 0, "Wed": 0, "Thu": 0, "Fri": 0, "Sat": 0, "Sun": 1])
        }
    }

    // MARK: - The drawer

    /// `Written` is what the drawer says out loud before the file leaves the
    /// device. `assertAddsUp` holds it to the file; this holds it to the store.
    func testTheSummaryDescribesWhatWasWritten() throws {
        let store = try ExportStore()
        let app = store.app()
        store.add(app, "2026-03-02T10:00:00Z", "wanted a break", .typed)
        store.add(app, "2026-03-04T10:00:00Z")
        store.add(app, "2026-03-05T10:00:00Z", asked: false)
        store.add(app, "2026-03-01T10:00:00Z", "just writing", .typed, surface: .manual)
        store.add(app, "2026-03-06T10:00:00Z", "stayed too long", .typed, surface: .closeIntent)
        store.add(app, "2026-03-07T10:00:00Z", "seeded", .typed, surface: .demoSeed)
        store.add(app, "2026-03-07T11:00:00Z", surface: .manual)

        let written = try export(store, now: "2026-03-08T12:00:00Z").written
        XCTAssertEqual(written.reaches, 3, "the number the mirror shows")
        XCTAssertEqual(written.withWords, 1, "of the reaches, as `answered` in the file")
        XCTAssertEqual(written.notes, 2)
        XCTAssertEqual(written.rows, 5)
        XCTAssertEqual(written.earliest, at("2026-03-01T10:00:00Z"), "the notes are in the file too")
        XCTAssertEqual(written.latest, at("2026-03-06T10:00:00Z"))
    }

    /// The drawer's date span (0093). Pinned in en_US and en_GB so the locale
    /// ordering is a fact rather than a hope, and pinned across a year boundary
    /// so the year rule cannot quietly regress.
    func testTheSpanReadsInTheReadersDateOrder() {
        let cal = Calendar(identifier: .gregorian)
        let march = date(2026, 3, 3)
        let october = date(2026, 10, 6)
        let now = date(2026, 10, 6)

        XCTAssertEqual(ExportDataSheet.spanLine(earliest: march, latest: october,
                                                now: now, calendar: cal,
                                                locale: Locale(identifier: "en_US"),
                                                timeZone: .gmt),
                       "From March 3 to October 6.")
        XCTAssertEqual(ExportDataSheet.spanLine(earliest: march, latest: october,
                                                now: now, calendar: cal,
                                                locale: Locale(identifier: "en_GB"),
                                                timeZone: .gmt),
                       "From 3 March to 6 October.")
    }

    func testASingleDaySaysOnRatherThanFromAndTo() {
        let cal = Calendar(identifier: .gregorian)
        let day = date(2026, 3, 3)
        XCTAssertEqual(ExportDataSheet.spanLine(earliest: day, latest: day,
                                                now: date(2026, 10, 6), calendar: cal,
                                                locale: Locale(identifier: "en_US"),
                                                timeZone: .gmt),
                       "All on March 3.")
    }

    /// Years appear when they carry information: a span that crosses one, and a
    /// span that sits wholly in a year that is not this one.
    func testTheYearAppearsWhenItIsLoadBearing() {
        let cal = Calendar(identifier: .gregorian)
        let now = date(2026, 10, 6)
        let us = Locale(identifier: "en_US")

        XCTAssertEqual(ExportDataSheet.spanLine(earliest: date(2025, 11, 2),
                                                latest: date(2026, 2, 14),
                                                now: now, calendar: cal, locale: us,
                                                timeZone: .gmt),
                       "From November 2, 2025 to February 14, 2026.")

        XCTAssertEqual(ExportDataSheet.spanLine(earliest: date(2025, 3, 3),
                                                latest: date(2025, 10, 6),
                                                now: now, calendar: cal, locale: us,
                                                timeZone: .gmt),
                       "From March 3, 2025 to October 6, 2025.",
                       "a log that ended last year must not read as this year's")

        XCTAssertNil(ExportDataSheet.spanLine(earliest: nil, latest: now))
    }

    /// The manifest, pinned (0093). It is user-facing copy, so it gets a golden
    /// and the house lint rather than a look at a screenshot. "Have reflections"
    /// stands right under the reaches, because it counts only those.
    func testTheManifestReadsAsTheDrawerShowsIt() {
        XCTAssertEqual(lines(reaches: 1_203, withWords: 412, notes: 81),
                       ["1,203 reaches.",
                        "412 have reflections.",
                        "81 notes and journal entries.",
                        "From March 3 to October 6."])
        XCTAssertEqual(ExportDataSheet.fileNote(for: written(reaches: 1_203, withWords: 412, notes: 81)),
                       "Your whole log as one JSON file, 419 kB. It explains itself to whoever reads it.")
    }

    /// A count of missing entries applies only to the dated list. Older
    /// answers may still appear verbatim in the summary.
    func testTheDrawerSaysWhoGetsTheWords() {
        for (count, missing) in [(0, nil), (1, "The dated list leaves out your oldest entry."),
                                 (1_615, "The dated list leaves out your \(1_615.formatted()) oldest entries.")] {
            let note = ExportDataSheet.askNote(leavingOut: count)
            XCTAssertTrue(note.contains("your own words included"), note)
            XCTAssertTrue(note.contains("that app's privacy rules apply"), note)
            XCTAssertEqual(note.contains("leaves out"), missing != nil, note)
            XCTAssertEqual(note.contains("The summary may still quote older answers you gave more than once."),
                           missing != nil, note)
            if let missing { XCTAssertTrue(note.contains(missing), note) }
            assertHouseRules(note)
        }
        assertHouseRules(ExportDataSheet.fileNote(for: written(reaches: 1, withWords: 1, notes: 0)))
    }

    /// One of everything reads as one, and a kind of entry the user does not
    /// have is not mentioned.
    func testTheManifestOfASmallLog() {
        XCTAssertEqual(lines(reaches: 1, withWords: 1, notes: 1).prefix(3),
                       ["1 reach.", "1 has a reflection.", "1 note or journal entry."])
        XCTAssertEqual(lines(reaches: 4, withWords: 0, notes: 0).prefix(3),
                       ["4 reaches.", "None have reflections yet.", "From March 3 to October 6."])
        XCTAssertEqual(lines(reaches: 0, withWords: 0, notes: 2).prefix(3),
                       ["No reaches yet.", "2 notes and journal entries.", "From March 3 to October 6."])
    }

    /// The zero case says so plainly and names no numbers. The drawer hides the
    /// verb here, since there is nothing to hand over.
    func testAnEmptyStoreGetsPlainLinesAndNoNumbers() {
        XCTAssertEqual(lines(reaches: 0, withWords: 0, notes: 0),
                       ["There is nothing to export yet.",
                        "Once you reach for a tracked app, it will be in here."])
    }

    func testEveryManifestLineIsLintClean() {
        for (reaches, withWords, notes) in [(1_203, 412, 81), (1, 1, 1), (4, 0, 0), (0, 0, 2), (0, 0, 0)] {
            lines(reaches: reaches, withWords: withWords, notes: notes).forEach { assertHouseRules($0) }
        }
    }

    // MARK: - Helpers

    /// An exported file: its text, what a parser makes of it, and what the app
    /// says about it.
    private struct File {
        let text: String
        let json: [String: Any]
        let written: ReflectionsExport.Written

        var notes: [String: String] { json["aboutThisFile"] as? [String: String] ?? [:] }
        var totals: [String: Any] { json["totals"] as? [String: Any] ?? [:] }
        func list(_ key: String) -> [[String: Any]] { json[key] as? [[String: Any]] ?? [] }

        /// An app's day lines, short: "2026-03-01 0 partly".
        func days(of app: String) -> [String] {
            list("days").filter { $0["app"] as? String == app }.map {
                "\($0["date"] ?? "") \($0["reaches"] ?? "")"
                    + ($0["trackedAllDay"] as? Bool == true ? "" : " partly")
            }
        }
    }

    private func export(_ store: ExportStore, now: String, zone: String = "GMT",
                        line: UInt = #line) throws -> File {
        try store.ctx.save()
        // A context that has nothing loaded, as after a launch.
        let ctx = ModelContext(store.ctx.container)
        let written = try XCTUnwrap(ReflectionsExport.write(
            ctx: ctx, now: at(now), timeZone: try XCTUnwrap(TimeZone(identifier: zone))))
        defer { ReflectionsExport.cleanup() }
        let data = try Data(contentsOf: written.url)
        XCTAssertEqual(written.bytes, data.count, "the size quoted is the size written", line: line)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let file = File(text: String(decoding: data, as: UTF8.self), json: json, written: written)
        assertAddsUp(file, line: line)
        return file
    }

    /// **The invariant that matters** (0093). The sums are redundant on purpose,
    /// so the one way they can hurt is by disagreeing with the list they sum up.
    private func assertAddsUp(_ file: File, line: UInt) {
        typealias Line = [String: Any]
        /// Reaches, asked and answered, counted from the words in the list.
        func counted(_ reaches: [Line]) -> [Int] {
            let words = reaches.map { $0["question"] as? String }
            return [words.count, words.filter { $0 != "not asked" }.count,
                    words.filter { $0 == "answered" }.count]
        }
        func added(_ lines: [Line]) -> [Int] {
            ["reaches", "asked", "answered"].map { key in
                lines.reduce(0) { $0 + ($1[key] as? Int ?? -1_000_000) }
            }
        }
        func hours(_ reaches: [Line]) -> [Int] {
            reaches.reduce(into: Array(repeating: 0, count: 24)) {
                $0[Int(($1["time"] as! String).dropFirst(11).prefix(2))!] += 1
            }
        }
        func weekdays(_ reaches: [Line]) -> [String: Int] {
            let none = ["Mon": 0, "Tue": 0, "Wed": 0, "Thu": 0, "Fri": 0, "Sat": 0, "Sun": 0]
            return reaches.reduce(into: none) {
                $0[weekday(of: String(($1["time"] as! String).prefix(10))), default: 0] += 1
            }
        }
        func own(_ list: [Line], _ app: Line) -> [Line] {
            list.filter { $0["app"] as? String == app["app"] as? String }
        }

        let reaches = file.list("reaches"), apps = file.list("apps")
        let months = file.list("months"), days = file.list("days")

        for (name, lines) in [("totals", [file.totals]), ("apps", apps), ("months", months)] {
            XCTAssertEqual(added(lines), counted(reaches), name, line: line)
        }
        XCTAssertEqual(file.totals["otherNotes"] as? Int, file.list("otherNotes").count, line: line)
        XCTAssertEqual(file.totals["firstReach"] as? String, reaches.last?["time"] as? String, line: line)
        XCTAssertEqual(file.totals["lastReach"] as? String, reaches.first?["time"] as? String, line: line)
        XCTAssertEqual(Set(apps.map { $0["app"] as? String }).count, apps.count,
                       "a name means one app", line: line)

        for (counts, reaches) in [(file.totals, reaches)] + apps.map({ ($0, own(reaches, $0)) }) {
            XCTAssertEqual(counts["reachesByHour"] as? [Int], hours(reaches), line: line)
            XCTAssertEqual(counts["reachesByWeekday"] as? [String: Int], weekdays(reaches), line: line)
        }
        for app in apps {
            let name = app["app"] as? String ?? ""
            let isKnown = !(app["tracked"] is NSNull)
            let itsReaches = own(reaches, app), itsMonths = own(months, app), itsDays = own(days, app)
            func inside(_ span: Any?, _ list: [Line], _ key: String) -> [Line] {
                list.filter { ($0[key] as! String).hasPrefix(span as! String) }
            }
            XCTAssertEqual(added([app]), counted(itsReaches), name, line: line)
            XCTAssertEqual(added(itsMonths), counted(itsReaches), name, line: line)
            XCTAssertEqual(added(itsDays), isKnown ? counted(itsReaches) : [0, 0, 0], name, line: line)
            XCTAssertEqual(app["daysTracked"] as? Int, isKnown ? itsDays.count : nil, name, line: line)
            for month in itsMonths {
                XCTAssertEqual(added([month]), counted(inside(month["month"], itsReaches, "time")),
                               "\(month)", line: line)
                XCTAssertEqual(month["daysTracked"] as? Int,
                               isKnown ? inside(month["month"], itsDays, "date").count : nil,
                               "\(month)", line: line)
            }
            for day in itsDays {
                XCTAssertEqual(added([day]), counted(inside(day["date"], itsReaches, "time")),
                               "\(day)", line: line)
            }
        }

        // In order, and one line for each app and day or month.
        func sorted(_ lines: [Line], by keys: [String]) {
            let order = lines.map { line in keys.map { line[$0] as? String ?? "" }.joined(separator: "\n") }
            XCTAssertEqual(order, Set(order).sorted(), line: line)
        }
        sorted(apps, by: ["app"])
        sorted(months, by: ["month", "app"])
        sorted(days, by: ["date", "app"])
        for list in [reaches, file.list("otherNotes")] {
            let times = list.map { at($0["time"] as! String) }
            XCTAssertEqual(times, times.sorted(by: >), "newest first", line: line)
        }

        XCTAssertEqual(file.written.reaches, reaches.count, line: line)
        XCTAssertEqual(file.written.notes, file.list("otherNotes").count, line: line)
        XCTAssertEqual(file.written.withWords, file.totals["answered"] as? Int, line: line)
    }

    /// One of everything a file can say: every way to be asked and to answer,
    /// both kinds of note, two months, a removal, an app about whose tracking
    /// nothing is known, and a mirror that is no app at all.
    private func everything() throws -> ExportStore {
        let store = try ExportStore()
        let app = store.app()
        store.track(app, from: "2026-02-20T09:00:00Z", to: "2026-03-02T18:00:00Z")
        store.track(app, from: "2026-03-05T08:00:00Z")
        store.add(app, "2026-02-21T07:10:00Z", "wanted a break", .typed)
        store.add(app, "2026-02-28T23:50:00Z", "waiting for the train", .spoken)
        store.add(app, "2026-03-01T00:05:00Z", "I opened Instagram on purpose.", .buttons)
        store.add(app, "2026-03-06T12:00:00Z", "I was bored, again", .mixed)
        store.add(app, "2026-03-06T13:00:00Z", "nobody wrote down how")
        store.add(app, "2026-03-06T14:00:00Z")
        store.add(app, "2026-03-07T15:00:00Z", asked: false)
        store.add(app, "2026-03-07T16:00:00Z", "just writing", .typed, surface: .manual)
        store.add(app, "2026-03-07T17:00:00Z", surface: .closeIntent)
        let unknown = store.app("Chess", key: nil)
        store.add(unknown, "2026-02-27T20:00:00Z", asked: false)
        store.add(unknown, "2026-03-04T21:30:00Z", "one game", .typed)
        let book = store.app("A book", key: nil)
        store.track(book, from: "2026-03-01T00:00:00Z")
        store.add(book, "2026-03-03T22:00:00Z", "to fall asleep", .typed, surface: .byHand)
        return store
    }

    /// The key orders found at every place in the file, such as "apps.tracked".
    /// A parser forgets the order, so this reads the text.
    private func keyOrders(in text: String) -> [String: Set<[String]>] {
        var found: [String: Set<[String]>] = [:]
        var open: [(place: String, keys: [String], isList: Bool)] = []
        var word = String.UnicodeScalarView()
        var isText = false, isEscaped = false
        for scalar in text.unicodeScalars {
            if isText {
                if !isEscaped, scalar == "\"" { isText = false } else { word.append(scalar) }
                isEscaped = !isEscaped && scalar == "\\"
                continue
            }
            switch scalar {
            case "\"":
                isText = true
                word = String.UnicodeScalarView()
            case ":":
                open[open.count - 1].keys.append(String(word))
            case "{", "[":
                let place = open.last.map { $0.isList ? $0.place : ($0.place.isEmpty ? "" : $0.place + ".") + $0.keys.last! }
                open.append((place ?? "", [], scalar == "["))
            case "}", "]":
                let closed = open.removeLast()
                if !closed.isList { found[closed.place, default: []].insert(closed.keys) }
            default:
                break
            }
        }
        return found
    }

    private func weekday(of date: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = calendar.component(.weekday, from: at(date + "T12:00:00Z"))
        return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][day - 1]
    }

    /// The rules for anything a person reads: no em dash (0035), and neither
    /// coaching nor shaming (0040, 0045).
    private func assertHouseRules(_ text: String, line: UInt = #line) {
        XCTAssertFalse(text.contains(ReviewLint.emDash), "em dash in \"\(text)\"", line: line)
        for phrase in ReviewLint.bannedPhrases + ReviewLint.shameVocabulary {
            XCTAssertFalse(text.lowercased().contains(phrase), "\"\(phrase)\" in \"\(text)\"", line: line)
        }
    }

    private func lines(reaches: Int, withWords: Int, notes: Int) -> [String] {
        ExportDataSheet.lines(
            for: written(reaches: reaches, withWords: withWords, notes: notes),
            now: date(2026, 10, 6), calendar: Calendar(identifier: .gregorian),
            locale: Locale(identifier: "en_US"), timeZone: .gmt)
    }

    private func written(reaches: Int, withWords: Int, notes: Int) -> ReflectionsExport.Written {
        ReflectionsExport.Written(url: URL(fileURLWithPath: "/dev/null"),
                                  reaches: reaches, notes: notes, withWords: withWords,
                                  earliest: date(2026, 3, 3), latest: date(2026, 10, 6),
                                  bytes: 419_430, ask: AskText.Message())
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }
}

/// A store in memory, with short ways to fill it.
@MainActor
struct ExportStore {
    let ctx: ModelContext

    init() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
    }

    func app(_ name: String = "Instagram", key: String? = "instagram",
             since: String = "2026-01-01T00:00:00Z") -> Target {
        let target = Target(displayName: name, urlScheme: "", catalogKey: key)
        target.trackedSince = at(since)
        ctx.insert(target)
        return target
    }

    func track(_ app: Target, from: String, to: String? = nil) {
        ctx.insert(TrackingPeriod(start: at(from), end: to.map(at), target: app))
    }

    @discardableResult
    func add(_ app: Target?, _ time: String, _ words: String? = nil, _ entry: InputMethod? = nil,
             asked: Bool = true, surface: Surface = .appIntent) -> Reach {
        let reach = Reach(target: app, at: at(time), surface: surface.rawValue, intercepted: asked,
                          reflection: words, inputMethod: entry?.rawValue)
        ctx.insert(reach)
        return reach
    }
}

private func at(_ time: String) -> Date { ISO8601DateFormatter().date(from: time)! }

private extension String {
    func contains(wholeWord word: String) -> Bool {
        range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))\\b",
              options: [.regularExpression, .caseInsensitive]) != nil
    }
}
