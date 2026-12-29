import SwiftData
import XCTest
@testable import ImpulseMirror

/// The names people type for mirrors of their own (0094): what is kept, when two
/// are one, and what a name leads to.
@MainActor
final class MirrorNameTests: XCTestCase {

    private func custom(_ name: String, tracked: Bool = true) -> Target {
        Target(displayName: name, urlScheme: "", isTracked: tracked, style: .notification)
    }

    // MARK: - Cleaning

    func testANameIsOneLineWithSingleSpaces() {
        XCTAssertEqual(MirrorName.clean("  Grand \t Theft\n\nAuto  "), "Grand Theft Auto")
        XCTAssertEqual(MirrorName.clean("The\u{00A0}TV"), "The TV", "a hard space is a space")
        XCTAssertEqual(MirrorName.clean("GTA"), "GTA")
    }

    func testANameWithNothingToReadIsRefused() {
        for typed in ["", "   ", "\n\t", "\u{200B}", "\u{200B} \u{2060}", "\u{FE0F}", "\u{0007}",
                      "\u{202E}", "\u{3164}"] {
            XCTAssertNil(MirrorName.clean(typed),
                         "accepted \(typed.unicodeScalars.map { String($0.value, radix: 16) })")
        }
    }

    /// The name is printed in the middle of sentences. A stray direction mark
    /// would reverse everything after it.
    func testControlAndDirectionMarksAreDropped() {
        XCTAssertEqual(MirrorName.clean("GT\u{0007}A"), "GTA")
        XCTAssertEqual(MirrorName.clean("\u{202E}GTA\u{202C}"), "GTA")
        XCTAssertEqual(MirrorName.clean("\u{2067}ספר\u{2069}"), "ספר")
    }

    /// Emoji and other scripts are names like any other, and none of them is
    /// taken apart: a family emoji is held together by marks that look, to a
    /// careless filter, like the ones above.
    func testEmojiAndOtherScriptsAreKeptWhole() {
        for name in ["🎮", "👨‍👩‍👧‍👦", "🏴‍☠️", "🇯🇵", "ゼルダの伝説", "کتاب", "ספר", "การ์ตูน", "किताब", "책", "❤️"] {
            XCTAssertEqual(MirrorName.clean(name), name)
        }
    }

    func testALongNameIsCutBetweenCharacters() {
        XCTAssertEqual(MirrorName.clean(String(repeating: "a", count: 200))?.count,
                       MirrorName.maxLength)

        let family = "👨‍👩‍👧‍👦"
        let families = MirrorName.clean(String(repeating: family, count: 60))
        XCTAssertEqual(families, String(repeating: family, count: MirrorName.maxLength),
                       "an emoji was cut in half")

        // The cut can land right after a space, and a stored name has none there.
        let words = String(repeating: "a", count: MirrorName.maxLength - 1) + " book"
        XCTAssertEqual(MirrorName.clean(words)?.count, MirrorName.maxLength - 1)

        XCTAssertEqual(MirrorName.clean("The Legend of Zelda: Tears of the Kingdom"),
                       "The Legend of Zelda: Tears of the Kingdom",
                       "a long title a person would really type is kept whole")
    }

    // MARK: - One name or two

    func testANameNeverSaysTheTwice() {
        XCTAssertEqual(MirrorName.afterArticle("The TV"), "TV")
        XCTAssertEqual(MirrorName.afterArticle("the Guardian"), "Guardian")
        for whole in ["The", "Theology", "GTA 6", "In the Dark"] {
            XCTAssertEqual(MirrorName.afterArticle(whole), whole)
        }
    }

    func testASentenceThatEndsInANameHasOneFullStop() {
        XCTAssertEqual(MirrorName.withFullStop("You didn't reach for Reddit"), "You didn't reach for Reddit.")
        let film = "Monsters, Inc."
        XCTAssertEqual(CustomMirrorCopy.hint(for: .mirror(film)), "You already have a mirror called Monsters, Inc.")
        XCTAssertEqual(CustomMirrorCopy.connectRowNote(film, style: .screen),
                       "So it asks by itself when you open Monsters, Inc.")
        XCTAssertTrue(MirrorStyle.count.blurb(app: film).hasSuffix("every time you open Monsters, Inc."))
        for name in ["Yahoo!", "Where's Waldo?", "Wait…", "ぷよぷよ！"] {
            XCTAssertEqual(MirrorName.withFullStop("You didn't reach for \(name)"), "You didn't reach for \(name)")
        }
    }

    func testCaseAccentsAndWidthDoNotMakeTwoNames() {
        XCTAssertEqual(MirrorName.key("GTA"), MirrorName.key("gta"))
        XCTAssertEqual(MirrorName.key("Café"), MirrorName.key("cafe"))
        XCTAssertEqual(MirrorName.key("ＴＶ"), MirrorName.key("tv"))
        XCTAssertEqual(MirrorName.key("❤️"), MirrorName.key("❤"), "one heart, two encodings")
    }

    /// Different words stay different names, in scripts where the difference is
    /// a mark, and in names where it is punctuation.
    func testDifferentNamesStayDifferent() {
        for (a, b) in [("ハート", "ハード"), ("C", "C++"), ("책", "척"), ("🎮", "🎲"),
                       ("Book", "Books"), ("PS4", "PS5")] {
            XCTAssertNotEqual(MirrorName.key(a), MirrorName.key(b), "\(a) and \(b) are two names")
        }
    }

    // MARK: - Finding the app somebody means

    /// Every app must be reachable by its own name and by each alias it answers
    /// to, or a name typed by hand would make a mirror that cannot open an app
    /// we know how to open.
    func testEveryCatalogAppIsFoundByItsNameAndAliases() {
        for entry in SchemeRegistry.known {
            for typed in [entry.name, entry.name.uppercased(), "  \(entry.name.lowercased()) "] {
                XCTAssertEqual(SchemeRegistry.entry(named: typed)?.key, entry.key, typed)
            }
            for alias in entry.aliases {
                XCTAssertEqual(SchemeRegistry.entry(named: alias)?.key, entry.key, alias)
            }
        }
    }

    func testAnAppIsFoundTheWayPeopleTypeIt() {
        XCTAssertEqual(SchemeRegistry.entry(named: "insta")?.name, "Instagram")
        XCTAssertEqual(SchemeRegistry.entry(named: "Ínstagram")?.name, "Instagram")
        XCTAssertEqual(SchemeRegistry.entry(named: "paramount plus")?.name, "Paramount+")
        XCTAssertEqual(SchemeRegistry.entry(named: "character ai")?.name, "Character.AI")
        XCTAssertEqual(SchemeRegistry.entry(named: "h and m")?.name, "H&M")
        XCTAssertEqual(SchemeRegistry.entry(named: "twitter")?.name, "X")
    }

    /// Whole names only. "TV" is not Apple TV, and "book" is not Facebook.
    func testPartOfAnAppsNameIsNotTheApp() {
        for typed in ["TV", "the tv", "book", "a book", "GTA", "games", "🎮", "", "+", "!!!"] {
            XCTAssertNil(SchemeRegistry.entry(named: typed), typed)
        }
    }

    // MARK: - What a name means

    func testANewNameIsNewAndComesBackCleaned() {
        guard case .new("Grand Theft Auto") = MirrorName.meaning(of: " Grand  Theft Auto ", among: [])
        else { return XCTFail("expected a new name") }
    }

    func testAnUnreadableNameIsUnusable() {
        guard case .unusable = MirrorName.meaning(of: " \u{200B} ", among: [])
        else { return XCTFail("expected nothing to come of it") }
    }

    func testACatalogAppIsTheApp() {
        guard case .app(let entry) = MirrorName.meaning(of: "facebook", among: [custom("GTA")])
        else { return XCTFail("expected the catalog's Facebook") }
        XCTAssertEqual(entry.key, "facebook")
    }

    func testAnExistingMirrorIsFoundWhetherOrNotItIsOnTheList() {
        let onList = custom("GTA"), removed = custom("Café", tracked: false)
        guard case .tracked(let a) = MirrorName.meaning(of: "gta", among: [onList, removed])
        else { return XCTFail("expected the tracked mirror") }
        XCTAssertEqual(a.id, onList.id)
        guard case .removed(let b) = MirrorName.meaning(of: "cafe", among: [onList, removed])
        else { return XCTFail("expected the removed mirror") }
        XCTAssertEqual(b.id, removed.id)
    }

    /// The day the catalog learns an app somebody already mirrors by hand. On
    /// the list, theirs wins, because the same name twice helps nobody. Off it,
    /// the catalog wins, because that mirror can open the app.
    func testAMirrorOnTheListBeatsTheCatalogAndARemovedOneDoesNot() {
        let theirs = custom("Instagram")
        guard case .tracked(let found) = MirrorName.meaning(of: "instagram", among: [theirs])
        else { return XCTFail("expected their own mirror") }
        XCTAssertEqual(found.id, theirs.id)

        theirs.isTracked = false
        guard case .app(let entry) = MirrorName.meaning(of: "instagram", among: [theirs])
        else { return XCTFail("expected the app") }
        XCTAssertEqual(entry.key, "instagram")
    }

    /// Two removed-and-retaken names can leave two rows with one name. The one
    /// on the list is the one they mean.
    func testTheMirrorOnTheListIsPreferredOverARemovedNamesake() {
        let old = custom("GTA", tracked: false), now = custom("GTA")
        guard case .tracked(let found) = MirrorName.meaning(of: "GTA", among: [old, now])
        else { return XCTFail("expected the tracked one") }
        XCTAssertEqual(found.id, now.id)
    }

    /// Two removed ones can share a name as well, once one was renamed to the
    /// other's. The last to go is the one they mean, wherever it is in the list.
    func testOfTwoRemovedNamesakesTheLastToGoIsMeant() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let store = ModelContext(try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        let now = Date()
        let first = custom("GTA", tracked: false), last = custom("GTA", tracked: false)
        for (target, windows) in [(first, [(900, 600)]), (last, [(800, 700), (500, 100)])] {
            // In a store, as they always are. iOS 17 stops the app when a
            // relationship of a row outside one is read.
            store.insert(target)
            for (start, end) in windows {
                let period = TrackingPeriod(start: now - Double(start), end: now - Double(end))
                store.insert(period)
                period.target = target
            }
        }
        for rows in [[first, last], [last, first]] {
            guard case .removed(let found) = MirrorName.meaning(of: "gta", among: rows)
            else { return XCTFail("expected a removed one") }
            XCTAssertEqual(found.id, last.id)
        }
    }

    /// Under a search, a name is offered until it is on the list. After that the
    /// row above the offer already says so.
    func testASearchIsOfferedAsANameOnlyWhileItIsNotOnTheList() {
        let onList = custom("Elden Ring"), removed = custom("Novel", tracked: false)
        let rows = [onList, removed]
        XCTAssertEqual(MirrorName.unclaimed("  gta 6 ", among: rows), "gta 6")
        XCTAssertEqual(MirrorName.unclaimed("novel", among: rows), "novel")
        XCTAssertEqual(MirrorName.unclaimed("elden", among: rows), "elden", "part of a name is another one")
        XCTAssertNil(MirrorName.unclaimed("elden ring", among: rows))
        XCTAssertNil(MirrorName.unclaimed(" ", among: rows))
    }

    /// Nor is the name of an app the same search has found. The offer may only
    /// go when it has: for "paramount plus" it is the one way to Paramount+.
    func testAnAppTheSearchFindsIsNotOfferedAsANameToo() {
        XCTAssertNil(MirrorName.unclaimed("safari", among: []))
        XCTAssertNil(MirrorName.unclaimed("twitter", among: []), "found as X")
        XCTAssertEqual(MirrorName.unclaimed("paramount plus", among: []), "paramount plus")
        XCTAssertEqual(MirrorName.unclaimed("TV", among: []), "TV", "Apple TV is another name")
        for app in SchemeRegistry.known {
            for typed in [app.name] + app.aliases where MirrorName.unclaimed(typed, among: []) == nil {
                XCTAssertFalse(AppSearch.sections([app], name: \.name, aliases: \.aliases, query: typed)
                    .flatMap(\.rows).isEmpty, "\(typed) is offered nowhere")
            }
        }
    }

    // MARK: - Renaming

    func testRenamingIsRefusedOnlyForANameThatIsTaken() {
        let gta = custom("GTA"), tv = custom("The TV"), gone = custom("Novel", tracked: false)
        let rows = [gta, tv, gone]
        XCTAssertNil(MirrorName.clash(renaming: gta, to: "GTA 6", among: rows))
        XCTAssertNil(MirrorName.clash(renaming: gta, to: "gta", among: rows),
                     "a new spelling of its own name")
        XCTAssertNil(MirrorName.clash(renaming: gta, to: "Novel", among: rows),
                     "only a removed mirror has that one")
        XCTAssertEqual(MirrorName.clash(renaming: gta, to: "the tv", among: rows),
                       .mirror("The TV"))
        XCTAssertEqual(MirrorName.clash(renaming: gta, to: "insta", among: rows),
                       .app("Instagram"))

        // A removed app from before 0059 can be put back from its row, and then
        // the name would be on the list twice.
        let old = Target(displayName: "Mine", urlScheme: "mine://", isTracked: false)
        XCTAssertEqual(MirrorName.clash(renaming: gta, to: "mine", among: rows + [old]),
                       .app("Mine"))
    }

    // MARK: - In a line of markdown

    /// The setup guide's instructions are read as markdown. Whatever somebody
    /// called their mirror has to come out of that the way they typed it.
    func testANameSurvivesMarkdown() throws {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        for name in ["GTA", "*GTA*", "**GTA**", "_a_b_", "`code`", "~~x~~", "[a](https://b.c)",
                     "a\\b", "<b>x</b>", "H&M", "C++", "1. One", "# One", "!", "\\", "🎮 *x*",
                     "https://example.com", "ゼルダ_伝説_"] {
            let line = "Set the app to \(MirrorName.inMarkdown(name)).\nChoose Is Opened."
            let read = try AttributedString(markdown: line, options: options)
            XCTAssertEqual(String(read.characters), "Set the app to \(name).\nChoose Is Opened.")
            XCTAssertTrue(read.runs.allSatisfy { $0.link == nil && $0.inlinePresentationIntent == nil },
                          "\(name) became formatting")
        }
    }
}
