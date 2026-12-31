import Foundation

/// How to build the automation in Shortcuts, step by step (0094): what
/// `ShortcutSetupGuide` draws. A pure function of the version of Shortcuts and
/// the app's name, so every word of both walks is tested without a screen.
///
/// Each step brings its own drawing. The two walks have different numbers of
/// steps, so a step's number no longer says which picture belongs to it.
struct ShortcutWalk {
    struct Step {
        let title: String
        /// Nil when the drawing says it all.
        let detail: AttributedString?
        let drawing: ShortcutStepArt.Drawing
    }

    let steps: [Step]

    /// What the drawings call the app in the automation's trigger. Shortcuts
    /// lists it there under its own name, which we do not know for a mirror the
    /// person named themself.
    let appInTrigger: String

    /// The live test is the last row, after however many steps there are.
    var testNumber: Int { steps.count + 1 }

    /// The action's name as it appears in Shortcuts, read from the action
    /// itself: the user has to find this exact string in a long list.
    static let actionName = String(localized: ReflectBeforeOpeningIntent.title)

    // Real content (Ananta's mocks, 2026-08-21): a one-line instruction and,
    // in the expanded row, a drawing of the screen it refers to. The last step
    // keeps the "same app" teaching — the single highest-failure detail
    // (0031) — as the *why* behind setting it twice.

    /// `opensApp` is false for a mirror the person named themself. We cannot send
    /// anyone on to it, which only the last step promises, and only our own
    /// action lists it under that name: the trigger lists the app itself.
    init(_ version: ShortcutsVersion, app name: String, opensApp: Bool = true) {
        appInTrigger = opensApp ? name : CustomMirrorCopy.appInTrigger
        // The lines are written around a stand-in for the app's name; `copy`
        // puts the real one in once the Markdown has been read.
        let app = Self.nameSlot
        func copy(_ markdown: String) -> AttributedString {
            Self.copy(markdown, app: name)
        }
        let inAction = opensApp
            ? "\(app) here too. That\u{2019}s how your mirror knows which app to send you on to."
            : "\(app) here. \(CustomMirrorCopy.inAction)"

        switch version {
        case .iOS26:
            steps = [
                // The link goes to the Automation tab, inline where the app
                // is first named (Ananta, 2026-08-24).
                // Without an automation yet there is no + there, only a blue
                // New Automation in the middle (seen on iOS 26.5, 0094).
                Step(title: "Create a new automation",
                     detail: copy("Open the [Shortcuts app](shortcuts://automations), go to "
                                  + "Automation, tap + or New Automation."),
                     drawing: .createAutomation),
                Step(title: "Select \u{201C}App\u{201D} as the trigger",
                     detail: copy("Scroll down a bit, or search \u{201C}app.\u{201D}"),
                     drawing: .appTrigger),
                Step(title: "Configure the automation",
                     detail: copy((opensApp ? "Set the app to \(app)." : CustomMirrorCopy.inTrigger)
                                  + "\nSelect \u{201C}Run Immediately\u{201D} to skip the pop-up "
                                  + "each time it runs."),
                     drawing: .configure),
                Step(title: "Tap \u{201C}Create New Shortcut\u{201D}",
                     detail: nil,
                     drawing: .createNewShortcut),
                Step(title: "Find \u{201C}\(Self.actionName)\u{201D}",
                     detail: copy("Search for \u{201C}\(Self.actionName).\u{201D} "
                                  + "Tap the result with our icon."),
                     drawing: .findAction),
                Step(title: "Set the app one more time",
                     detail: copy("Apple doesn\u{2019}t tell us which app triggered the shortcut, "
                                  + "so choose \(inAction)\n"
                                  + "When you\u{2019}re done, tap \u{2713} to save."),
                     drawing: .setApp),
            ]

        case .iOS27:
            steps = [
                // iPhones with Apple Intelligence first ask what the shortcut
                // should do, and nothing here can tell which iPhone this is.
                // "If you see it" works on both, and on the "Preparing
                // support" screen, which has Edit but no question yet. The +
                // is said to be on All Shortcuts because Library, one page
                // back, has no + and an Edit of its own.
                Step(title: "Create a new shortcut",
                     detail: copy("Open a [new shortcut](shortcuts://create-shortcut), or tap + "
                                  + "at the bottom of All Shortcuts.\n"
                                  + "Then tap Edit at the top right, if you see it."),
                     drawing: .newShortcut),
                Step(title: "Select \u{201C}App\u{201D} as the trigger",
                     detail: copy("Tap Automation, then scroll down to Apps and tap App."),
                     drawing: .triggerList),
                Step(title: opensApp ? "Set the app to \(name)" : "Set the app",
                     detail: copy("Tap the blue App"
                                  + (opensApp ? " and choose \(app)." : ". " + CustomMirrorCopy.inTrigger)
                                  + " Leave it on Opened."),
                     drawing: .triggerApp),
                Step(title: "Find \u{201C}\(Self.actionName)\u{201D}",
                     detail: copy("Search for it at the bottom of the same screen. "
                                  + "Tap the result with our icon."),
                     drawing: .searchAction),
                // Not "Apple doesn't tell us": iOS 27 can. Our action does not
                // ask yet, so the app is still set twice, for a reason that is
                // true either way.
                Step(title: "Set the app one more time",
                     detail: copy("Tap App in the new block and choose \(inAction)\n"
                                  + "Then tap the back arrow at the top left. It saves by itself."),
                     drawing: .actionApp),
            ]
        }
    }

    // MARK: - Names are data

    /// Stands in for the app's name while a line is read as Markdown. Two
    /// characters that only mean something side by side: the first alone is the
    /// Apple logo, which a name may well contain.
    private static let nameSlot = "\u{F8FF}\u{E000}"

    /// Our own Markdown, with the app's name put in after it is read. A name
    /// is not Markdown: read together, the `*` of a name used twice in a line
    /// turned the words between into italics, and a `[` could break the link.
    ///
    /// Whitespace is kept because a lone `\n` is a deliberate small line break
    /// here, and the default parser folds it into a space.
    static func copy(_ markdown: String, app name: String) -> AttributedString {
        let line = (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
        // Front to back, looking only at what is still to come, so whatever a
        // name contains is never taken for another place to put it.
        var filled = AttributedString()
        var next = line.startIndex
        while let slot = line[next...].range(of: nameSlot) {
            filled.append(line[next..<slot.lowerBound])
            filled.append(AttributedString(name))
            next = slot.upperBound
        }
        filled.append(line[next...])
        return filled
    }
}

// MARK: - The other words that depend on the version

extension ShortcutsVersion {
    /// Added to the test's "Your mirror didn't run." On iOS 27 an automation
    /// has a switch of its own (0094). It is also behind the arrow next to
    /// Opened, but whoever reads this has left that screen, and the list shows
    /// at a glance whether there is an automation for the app at all.
    var didNotRunHint: String {
        switch self {
        case .iOS26: ""
        case .iOS27:
            " In Shortcuts, go back to Library, tap Automation, "
            + "and make sure yours is switched on."
        }
    }

    /// The fix when an automation ran with no app chosen (0031). It cannot
    /// name the app: that automation is precisely the one that does not say.
    var missingAppSteps: [(title: String, detail: String)] {
        switch self {
        case .iOS26:
            [("Find the automation",
              "In Shortcuts, go to Automation and open the one "
              + "for the app you just tried to open."),
             ("Tap \u{201C}\(ShortcutWalk.actionName)\u{201D}",
              "It\u{2019}s the card under Do."),
             ("Set the app",
              "Tap the App field, even if it looks set. Choose the app that triggers "
              + "the automation or the name you gave its mirror. Tap \u{2713} to save.")]
        case .iOS27:
            [("Find the automation",
              "In Shortcuts, go back to Library and tap Automation. "
              + "Tap the one for the app you just tried to open, "
              + "then Edit at the top right, if you see it."),
             ("Set the app",
              "In the block with our icon, tap the App field, even if it looks set. "
              + "Choose the app from the block above or the name you gave its mirror."),
             ("Tap the back arrow",
              "It\u{2019}s at the top left. It saves by itself.")]
        }
    }
}
