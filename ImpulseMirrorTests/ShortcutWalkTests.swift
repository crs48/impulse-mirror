import XCTest
import SwiftUI
@testable import ImpulseMirror

/// The setup guide's words, for both versions of Shortcuts (0094). Nobody here
/// can run iOS 27 yet, so what a test can hold still is held here: which steps
/// a person gets, that the old ones did not move, and that the new ones do not
/// send anyone to a screen iOS 27 took away.
final class ShortcutWalkTests: XCTestCase {

    // MARK: - Which Shortcuts

    func testTheSystemVersionDecides() {
        XCTAssertEqual(ShortcutsVersion.choose(systemHasIOS27: false, arguments: []), .iOS26)
        XCTAssertEqual(ShortcutsVersion.choose(systemHasIOS27: true, arguments: []), .iOS27)
    }

    func testAnArgumentForcesEitherVersion() {
        for systemHasIOS27 in [true, false] {
            XCTAssertEqual(ShortcutsVersion.choose(systemHasIOS27: systemHasIOS27,
                                                   arguments: ["-previewShortcuts27"]), .iOS27)
            XCTAssertEqual(ShortcutsVersion.choose(systemHasIOS27: systemHasIOS27,
                                                   arguments: ["-previewShortcuts26"]), .iOS26)
        }
    }

    func testCurrentMatchesTheSystemTheTestsRunOn() {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCTAssertEqual(ShortcutsVersion.current, major >= 27 ? .iOS27 : .iOS26)
    }

    // MARK: - iOS 26 and earlier

    /// Word for word what shipped before iOS 27. People are still on it, and
    /// its Shortcuts has not changed.
    func testTheOldStepsAreUnchanged() {
        let walk = ShortcutWalk(.iOS26, app: "Reddit")
        XCTAssertEqual(walk.steps.map(\.title), [
            "Create a new automation",
            "Select “App” as the trigger",
            "Configure the automation",
            "Tap “Create New Shortcut”",
            "Find “Reflect Before Opening”",
            "Set the app one more time",
        ])
        XCTAssertEqual(walk.steps.map { $0.detail.map(plain) }, [
            "Open the Shortcuts app, go to Automation, tap + or New Automation.",
            "Scroll down a bit, or search “app.”",
            "Set the app to Reddit.\n"
                + "Select “Run Immediately” to skip the pop-up each time it runs.",
            nil,
            "Search for “Reflect Before Opening.” Tap the result with our icon.",
            "Apple doesn’t tell us which app triggered the shortcut, so choose Reddit here "
                + "too. That’s how your mirror knows which app to send you on to.\n"
                + "When you’re done, tap ✓ to save.",
        ])
        XCTAssertEqual(walk.steps.map(\.drawing),
                       [.createAutomation, .appTrigger, .configure,
                        .createNewShortcut, .findAction, .setApp])
    }

    func testTheIOS26FixForAMissingAppIncludesNamedMirrors() {
        let fix = ShortcutsVersion.iOS26.missingAppSteps
        XCTAssertEqual(fix.map(\.title), ["Find the automation",
                                          "Tap “Reflect Before Opening”",
                                          "Set the app"])
        XCTAssertEqual(fix.map(\.detail), [
            "In Shortcuts, go to Automation and open the one for the app you just tried to open.",
            "It’s the card under Do.",
            "Tap the App field, even if it looks set. Choose the app that triggers "
                + "the automation or the name you gave its mirror. Tap ✓ to save.",
        ])
        XCTAssertEqual(ShortcutsVersion.iOS26.didNotRunHint, "")
    }

    // MARK: - iOS 27 and later

    /// Word for word and picture by picture, like the old ones. Nobody here can
    /// follow them on a phone, so a slip would otherwise go unnoticed.
    func testTheNewStepsReadAsWritten() {
        let walk = ShortcutWalk(.iOS27, app: "Reddit")
        XCTAssertEqual(walk.steps.map(\.title), [
            "Create a new shortcut",
            "Select “App” as the trigger",
            "Set the app to Reddit",
            "Find “Reflect Before Opening”",
            "Set the app one more time",
        ])
        XCTAssertEqual(walk.steps.map { $0.detail.map(plain) }, [
            "Open a new shortcut, or tap + at the bottom of All Shortcuts.\n"
                + "Then tap Edit at the top right, if you see it.",
            "Tap Automation, then scroll down to Apps and tap App.",
            "Tap the blue App and choose Reddit. Leave it on Opened.",
            "Search for it at the bottom of the same screen. Tap the result with our icon.",
            "Tap App in the new block and choose Reddit here too. That’s how your mirror knows "
                + "which app to send you on to.\n"
                + "Then tap the back arrow at the top left. It saves by itself.",
        ])
        XCTAssertEqual(walk.steps.map(\.drawing),
                       [.newShortcut, .triggerList, .triggerApp, .searchAction, .actionApp])
    }

    func testTheNewFixForAMissingAppReadsAsWritten() {
        let fix = ShortcutsVersion.iOS27.missingAppSteps
        XCTAssertEqual(fix.map(\.title), ["Find the automation",
                                          "Set the app",
                                          "Tap the back arrow"])
        XCTAssertEqual(fix.map(\.detail), [
            "In Shortcuts, go back to Library and tap Automation. Tap the one for the app you "
                + "just tried to open, then Edit at the top right, if you see it.",
            "In the block with our icon, tap the App field, even if it looks set. "
                + "Choose the app from the block above or the name you gave its mirror.",
            "It’s at the top left. It saves by itself.",
        ])
    }

    /// iOS 27 took these out of Shortcuts. Naming one sends a person looking
    /// for something that is not there.
    func testTheNewWordsNameNothingIOS27TookAway() {
        let gone = ["Run Immediately", "Run After Confirmation", "Ask Before Running",
                    "Create New Shortcut", "Get Started", "New Automation",
                    "Automation tab", "Is Opened", "under Do", "Next", "Done",
                    "\u{2713}", "tick", "checkmark"]
        for line in wordsOnIOS27(app: "Reddit") {
            for word in gone {
                XCTAssertFalse(line.contains(word), "\u{201C}\(word)\u{201D} is gone: \(line)")
            }
        }
    }

    func testTheNewWordsKeepTheHouseRules() {
        for line in wordsOnIOS27(app: "Reddit") {
            XCTAssertFalse(line.contains("\u{2014}"), "no em dashes: \(line)")
            XCTAssertFalse(line.contains("Apple doesn"),
                           "iOS 27 can say which app it was: \(line)")
        }
    }

    /// The test's extra sentence. It starts from any screen of Shortcuts: a
    /// person reads it back in this app, with the automation closed.
    func testAFailedTestPointsAtTheSwitch() {
        XCTAssertEqual(ShortcutsVersion.iOS27.didNotRunHint,
                       " In Shortcuts, go back to Library, tap Automation, "
                           + "and make sure yours is switched on.")
    }

    // MARK: - Both

    /// The live test comes after the steps, however many there are.
    func testTheTestIsNumberedAfterTheSteps() {
        XCTAssertEqual(ShortcutWalk(.iOS26, app: "Reddit").testNumber, 7)
        XCTAssertEqual(ShortcutWalk(.iOS27, app: "Reddit").testNumber, 6)
    }

    /// People search Shortcuts for these exact words, so they are the action's
    /// own title and not a copy of it.
    func testTheActionIsCalledWhatShortcutsCallsIt() {
        let title = String(localized: ReflectBeforeOpeningIntent.title)
        for version in ShortcutsVersion.allCases {
            let titles = ShortcutWalk(version, app: "Reddit").steps.map(\.title)
            XCTAssertTrue(titles.contains("Find \u{201C}\(title)\u{201D}"), "\(version)")
        }
    }

    /// The single highest-failure detail (0031): the app is set twice, and
    /// both steps name it.
    func testBothPlacesToSetTheAppNameIt() {
        for version in ShortcutsVersion.allCases {
            let naming = ShortcutWalk(version, app: "Reddit").steps
                .filter { $0.detail.map(plain)?.contains("Reddit") == true }
            XCTAssertEqual(naming.count, 2, "\(version)")
            XCTAssertEqual(naming.last?.title, "Set the app one more time")
        }
    }

    /// A mirror somebody named themself is built the same way. Only the promise
    /// to send them on to it goes, because we cannot (0094).
    func testAMirrorWeCannotOpenPromisesNothing() {
        for version in ShortcutsVersion.allCases {
            let named = ShortcutWalk(version, app: "GTA", opensApp: false).steps.map { $0.detail.map(plain) }
            XCTAssertFalse(named.contains { $0?.contains("send you") == true }, "\(version)")
        }
    }

    /// Shortcuts lists apps under their own names, so nobody finds "My bank" in
    /// the trigger. Only our own action knows that name.
    func testANameOfTheirOwnIsOnlyLookedForWhereItIs() {
        for version in ShortcutsVersion.allCases {
            let walk = ShortcutWalk(version, app: "My bank", opensApp: false)
            let lines = walk.steps.map { $0.title + " " + ($0.detail.map(plain) ?? "") }
            XCTAssertEqual(lines.indices.filter { lines[$0].contains("My bank") }, [lines.count - 1], "\(version)")
            XCTAssertTrue(lines[lines.count - 1].contains(
                "choose My bank here. It\u{2019}s in the list under the name you gave it."), "\(version)")
            XCTAssertEqual(lines.filter {
                $0.contains("Choose the app this mirror is for. It\u{2019}s there under its own name.")
            }.count, 1, "\(version)")
            XCTAssertEqual(walk.appInTrigger, "Your app")
            XCTAssertEqual(ShortcutWalk(version, app: "Reddit").appInTrigger, "Reddit")
        }
    }

    /// Each drawing belongs to one step of one version.
    func testEveryDrawingIsUsedOnce() {
        let used = ShortcutsVersion.allCases
            .flatMap { ShortcutWalk($0, app: "Reddit").steps.map(\.drawing) }
        XCTAssertEqual(used.count, ShortcutStepArt.Drawing.allCases.count)
        XCTAssertEqual(Set(used), Set(ShortcutStepArt.Drawing.allCases))
    }

    /// The screen above them says "Three steps fix it."
    func testAMissingAppTakesThreeStepsToFix() {
        for version in ShortcutsVersion.allCases {
            XCTAssertEqual(version.missingAppSteps.count, 3, "\(version)")
        }
    }

    // MARK: - Links

    /// Step 1 is the only step with a link, and it goes somewhere
    /// `ShortcutsApp` knows. Nobody has found out what the old link does on
    /// iOS 27, so it must not turn up there.
    func testStepOneLinksToTheRightPlace() {
        XCTAssertEqual(links(in: .iOS26, app: "Reddit"), [ShortcutsApp.automationsTab])
        XCTAssertEqual(links(in: .iOS27, app: "Reddit"), [ShortcutsApp.newShortcut])
        XCTAssertNotNil(ShortcutsApp.automationsTab)
        XCTAssertNotNil(ShortcutsApp.newShortcut)
        for version in ShortcutsVersion.allCases {
            let first = ShortcutWalk(version, app: "Reddit").steps.first?.detail
            XCTAssertEqual(first?.runs.filter { $0.link != nil }.count, 1, "\(version)")
        }
    }

    func testFindingAnAutomationOpensTheTabOnlyWhereThereIsOne() {
        XCTAssertEqual(ShortcutsApp.automations(in: .iOS26), ShortcutsApp.automationsTab)
        XCTAssertEqual(ShortcutsApp.automations(in: .iOS27), ShortcutsApp.app)
        XCTAssertNotNil(ShortcutsApp.app)
    }

    // MARK: - Names

    /// A name is data. The guide's lines are Markdown, and a name read along
    /// with them could turn words into italics or take over step 1's link.
    func testNamesComeOutAsTyped() {
        let names = ["H&M", "E*TRADE", "Disney+", "*x*", "**x**", "_x_", "~~x~~", "`x`",
                     "[", "]", "a]b", "[x](https://example.com)", "](x)", "\\", "\\*", "<b>x</b>",
                     "&amp;", "https://example.com", "%@", "\\(app)", "\u{F8FF}\u{E000}x",
                     "1. One", "# One", "C++", "\u{1F3AE} *x*", "ゼルダ_伝説_",
                     String(repeating: "Very Long Name ", count: 12)]
        for version in ShortcutsVersion.allCases {
            let expected = links(in: version, app: "Reddit")
            for name in names {
                let steps = ShortcutWalk(version, app: name).steps
                let model = ShortcutWalk(version, app: "Reddit").steps
                for (step, plainStep) in zip(steps, model) {
                    XCTAssertEqual(step.title,
                                   plainStep.title.replacingOccurrences(of: "Reddit", with: name),
                                   "\(version) \(name)")
                    XCTAssertEqual(step.detail.map(plain),
                                   plainStep.detail.map(plain)?
                                       .replacingOccurrences(of: "Reddit", with: name),
                                   "\(version) \(name)")
                    XCTAssertFalse(step.detail?.runs.contains { $0.inlinePresentationIntent != nil }
                                   ?? false, "no bold or italics: \(version) \(name)")
                }
                XCTAssertEqual(links(in: version, app: name), expected, "\(version) \(name)")
            }
        }
    }

    /// The lines hold a stand-in where the name goes. A name may contain it, or
    /// half of it (the Apple logo), and may even complete it once it is in.
    func testANameIsNeverTakenForItsPlaceInTheLine() {
        for name in ["\u{F8FF}TV", "\u{F8FF}", "\u{E000}", "\u{F8FF}\u{E000}",
                     "\u{F8FF}\u{F8FF}\u{E000}\u{E000}"] {
            let line = ShortcutWalk(.iOS27, app: name).steps[2].detail.map(plain)
            XCTAssertEqual(line, "Tap the blue App and choose \(name). Leave it on Opened.")
        }
    }

    // MARK: - Drawings

    /// The narrowest iPhone is 375 points wide, which leaves a drawing 311.
    /// Painted and looked at, because asking for its size proves little: the
    /// row that wraps a sentence answers with the width it was offered, however
    /// far a part runs out of it.
    @MainActor
    func testDrawingsFitTheNarrowestPhone() throws {
        let names = ["X", "Reddit", "Candy Crush Saga", "Honkai Star Rail",
                     String(repeating: "Very Long Name ", count: 6),
                     String(repeating: "W", count: 60)]
        let width = 311, margin = 60
        for drawing in ShortcutStepArt.Drawing.allCases {
            for name in names {
                let art = ShortcutStepArt(drawing: drawing, app: name, appInTrigger: name)
                    .frame(width: CGFloat(width))
                    .padding(.horizontal, CGFloat(margin))
                let image = try XCTUnwrap(ImageRenderer(content: art).cgImage)
                // The grey stage fills the width, so this is also how we know
                // that there is a picture at all.
                XCTAssertEqual(try paintedColumns(image), margin..<(margin + width),
                               "\(drawing) with \(name)")
            }
        }
    }

    // MARK: - Helpers

    private func plain(_ line: AttributedString) -> String { String(line.characters) }

    /// From the first column of an image with anything in it to the last.
    private func paintedColumns(_ image: CGImage) throws -> Range<Int> {
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let painted = (0..<width).filter { column in
            (0..<height).contains { pixels[($0 * width + column) * 4 + 3] != 0 }
        }
        return try XCTUnwrap(painted.first)..<(XCTUnwrap(painted.last) + 1)
    }

    private func links(in version: ShortcutsVersion, app: String) -> [URL?] {
        var found: [URL?] = []
        for step in ShortcutWalk(version, app: app).steps {
            for run in step.detail?.runs ?? AttributedString().runs where run.link != nil {
                found.append(run.link)
            }
        }
        return found
    }

    /// Everything a person on iOS 27 reads about Shortcuts.
    private func wordsOnIOS27(app: String) -> [String] {
        let walk = ShortcutWalk(.iOS27, app: app)
        return walk.steps.map(\.title)
            + walk.steps.compactMap { $0.detail.map(plain) }
            + ShortcutsVersion.iOS27.missingAppSteps.flatMap { [$0.title, $0.detail] }
            + [ShortcutsVersion.iOS27.didNotRunHint]
    }
}
