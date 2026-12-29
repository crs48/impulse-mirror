import Foundation

/// The words around mirrors people name themselves (0094), in one place for the
/// reason `PausePhrase` is: the way in, the naming screen, the page and the
/// styles list all describe one thing, and a test can read every line of it.
///
/// Two facts have to come through wherever they matter. It need not be an app.
/// And when it is one, we cannot send the person back to it, which is why it
/// asks with a notification unless they choose otherwise. So the lines about
/// what an open will do take the mirror's style.
enum CustomMirrorCopy {

    // MARK: Finding it

    static let addRow = "Name your own mirror"
    static let addRowDetail = "For an app we don't list, a console game, the TV, a book."
    static let searchNote = "Not in the list, or not an app at all? Add it by name."
    static func searchChip(_ name: String) -> String { "Add \u{201C}\(name)\u{201D}" }
    /// Where a catalog app says "Test" or "Working".
    static let onYourList = "On your list"

    // MARK: Naming it

    static let namingTitle = "Name Your Mirror"
    static let namingNote = "It can be an app we don't list, or not an app at all: "
                          + "a console game, the TV, a book."
    static let namingAction = "Add Mirror"
    static let renamingTitle = "Rename Mirror"
    static let renamingAction = "Save Name"
    static let alreadyThere = "Continue"

    /// What a name will do, said while it can still be changed.
    static func hint(for meaning: MirrorName.Meaning, among rows: [Target]) -> String? {
        switch meaning {
        case .unusable, .new:
            return nil
        case .tracked:
            return "That one is already on your list."
        case .removed:
            return "You had this one before. Its history comes back with it."
        case .app(let entry):
            if rows.contains(where: { $0.isTracked && $0.catalogKey == entry.key }) {
                return "\(entry.name) is already on your list."
            }
            return "We know \(entry.name), so we'll set it up as the app. "
                 + "If you mean something else, try another name."
        }
    }

    static func hint(for clash: MirrorName.Clash) -> String {
        switch clash {
        case .mirror(let name):
            return MirrorName.withFullStop("You already have a mirror called \(name)")
        case .app(let name):
            return "We know \(name). Add it from the list instead, and we can open it for you."
        }
    }

    // MARK: Once it has a name

    static func added(_ name: String) -> String { "\(name) is on your list." }
    static let byHandTitle = "When you're about to start"
    static func byHandNote(_ name: String) -> String {
        "Open \(name) here and tap \u{201C}\(reachAction)\u{201D}. "
            + "Each one is counted, and you can say why."
    }
    static let connectTitle = "If it's an app on this iPhone"
    static func connectNote(_ name: String, style: MirrorStyle) -> String {
        switch style {
        case .screen:
            return "It can ask by itself. " + style.blurb(app: name, opensApp: false)
        case .notification:
            return "It can ask by itself. We can't send you back to \(name) afterwards, so it asks "
                + "with a notification: \(name) opens as usual, it's counted, and you can still answer."
        case .count:
            return "It can count by itself. \(name) opens as usual, your mirror counts it, "
                + "and nothing comes up."
        }
    }
    static let connectAction = "Connect it to an app"

    // MARK: Connecting it
    //
    // The guide's lines that lean on being able to open the app. Everything else
    // in it is as true here as anywhere.

    /// The app is chosen twice, from two lists: Shortcuts' own has it under its
    /// real name, our action's under the name they gave the mirror.
    static let inTrigger = "Choose the app this mirror is for. It\u{2019}s there under its own name."
    static let appInTrigger = "Your app"
    static let inAction = "It\u{2019}s in the list under the name you gave it."
    static func wrongApp(_ name: String) -> String {
        "choose \(name) in \u{201C}\(ShortcutWalk.actionName).\u{201D}"
    }
    static func testNote(_ name: String, style: MirrorStyle) -> String {
        let act = "We can't open \(name) for you, so start the test, open it yourself, "
                + "then come back here. "
        switch style {
        case .screen:
            return act + "Your mirror should come up in front of it."
        case .notification:
            return act + "A push notification should arrive as it opens."
        case .count:
            return act + "Nothing should come up, and your mirror should count it."
        }
    }
    static let testAction = "Start Test"
    static func testWaiting(_ name: String) -> String {
        "Now open \(name), then come back here."
    }
    /// Only a screen that comes up first leaves them a way back to find.
    static func diagramEnd(_ name: String, style: MirrorStyle) -> String {
        style == .screen ? "you go back to \(name)" : "\(name) opens"
    }

    // MARK: Its page

    /// "It", because the page is already about one thing, and the same words
    /// have to do for a game, a book and the TV.
    static let reachAction = "I'm Reaching for It"
    /// The same act from the home, where the row has to say which one.
    static func reachMenuItem(_ name: String) -> String { "I'm reaching for \(name)" }
    static func connectRowNote(_ name: String, style: MirrorStyle) -> String {
        MirrorName.withFullStop("So it \(style == .count ? "counts" : "asks") by itself when you open \(name)")
    }
    static let nameRow = "Name"
    static func removeHint(_ name: String) -> String { "Takes \(name) off your list" }
    /// The last line of the remove drawer, where an app says it can be turned
    /// back on.
    static let removalUndo = "You can bring it back at any time by adding the same name"
    static func journalEmpty(_ name: String) -> String {
        "Reflections you write or speak about \(name) show up here."
    }

    // MARK: The styles list

    static let noStylesYet = "Your mirrors only ask when you tap them, "
                           + "so there is no style to choose yet."
}
