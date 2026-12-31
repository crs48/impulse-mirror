import Foundation

/// The words the export uses, and what it says about itself (0094).
///
/// Every word that can stand as a value is a constant here, and the notes
/// explain it through that same constant, so the file cannot use a word it does
/// not explain. The notes describe the file and never tell the reader what to
/// do: an assistant rightly distrusts orders it finds inside a file.
enum ExportWords {
    // `question`
    static let answered = "answered"
    static let notAnswered = "not answered"
    static let notAsked = "not asked"

    // `reflectionEntry`
    static let typed = "typed"
    static let spoken = "spoken"
    static let buttons = "picked from buttons"
    static let mixed = "mixed"
    static let unknownEntry = "unknown"

    // `recorded`
    static let automatically = "automatically"
    static let byHand = "by hand"

    // `kind`
    static let journal = "journal"
    static let afterClosing = "after closing"

    /// Where a row came from: `recorded` for a reach, `kind` for any other note,
    /// nil for the DEBUG fabrications, which are never exported (0054).
    ///
    /// No `default`, so a new surface stops the build until someone has chosen
    /// its word. This only names a row. Whether it counts as a reach is
    /// `MirrorStats.uncounted`'s to say.
    static func origin(of surface: Surface?) -> String? {
        switch surface {
        case .appIntent, .deepLink, .safariExt, .macAppOpen: return automatically
        case .byHand:                                        return byHand
        case .manual:                                        return journal
        case .closeIntent:                                   return afterClosing
        case .preview, .demoSeed:                            return nil
        // Written by a build with other surfaces. It counts everywhere else, so
        // it is a reach here too.
        case nil:                                            return automatically
        }
    }

    /// How words were entered. Nil: there are words, but the row does not say.
    static func entry(_ method: InputMethod?) -> String {
        switch method {
        case .typed:   return typed
        case .spoken:  return spoken
        case .buttons: return buttons
        case .mixed:   return mixed
        case nil:      return unknownEntry
        }
    }

    /// Why a reach can have no question. The one place that says so: anything
    /// new that keeps the app from asking is added to this phrase.
    static let whyNotAsked =
        "usually because they had paused the questions, had set that app to only count, or had been asked about it a short time before"
    /// The same in `AskText`, where the person speaks for themselves.
    static let whyIWasNotAsked =
        "usually because I had paused the questions, had set that app to only count, or had been asked about it a short time before"

    /// `aboutThisFile`, in this order. What is not recorded comes early, because
    /// guessing at it did the most harm.
    static let about: KeyValuePairs<String, String> = [
        "whatThisIs":
            "One person's own record from the app Impulse Mirror. When they open an app they chose to track, Impulse Mirror notes the time and can ask what brought them there. It never blocks an app. Some entries may not be apps: they can also track something they named themselves, such as a console game or a book.",
        "notRecorded":
            "Nothing in this file shows whether they went on to use the app or turned back, how long they stayed, why a question was not asked on a given day, or anything about apps that are not tracked. A blank answer does not mean they turned back, and '\(notAsked)' does not mean the app was blocked.",
        "reaches":
            "A reach is one time they went to open a tracked app, whatever they did next. Opening it again within \(Int(RetriggerGuard.window)) seconds usually belongs to the same reach. The list called reaches has one line for each, newest first.",
        "question":
            "Whether they were asked what brought them there, and whether they answered. \(answered): their reason is in reflection. \(notAnswered): the question was shown, on screen or as a notification, and no answer is saved. \(notAsked): no question was shown, \(whyNotAsked).",
        "reflection":
            "The reason they gave, null when none is saved. reflectionEntry is how it was entered. \(typed): their own words. \(spoken): their own words, turned into text by the device, which can mishear. \(buttons): the app wrote the sentence from choices they tapped, so the wording is the app's. \(mixed): more than one of these; it counts as their own words, though part of it may be the app's. \(unknownEntry): how it was entered was not saved.",
        "recorded":
            "How the reach got into the list. \(automatically): the device reported that the app was opened. \(byHand): they logged it themselves with a button, as they do for something they named themselves, such as a console game or a book. Any they did not log are missing.",
        "counts":
            "reaches, asked and answered mean the same wherever they stand: the number of reaches, how many of those showed a question, and how many were answered. answered divided by asked is how often they answer when asked. totals, apps, months and days are all added up from the list called reaches.",
        "tracked":
            "The periods in which the app was on their list of tracked apps; 'to' is null if it still was at the export. daysTracked counts every day with some tracking. It differs between apps and between months, so the fair comparison is reaches divided by daysTracked, for each app on its own: the sum of all apps also rises whenever an app is added. When the periods are not known, both are null and the app has no lines in days.",
        "days":
            "One line for each app and day it was tracked. A 0 means no reach was recorded: they did not open the app, or the device did not report it, for example because the app's automation in Shortcuts was never set up or was switched off, or they did not log it by hand. A day without a line was not tracked: that is missing, not zero. trackedAllDay is false on a day tracking started or stopped, and on the day of the export, so that day may read low.",
        "times":
            "Every time is in the time zone the device was set to when this file was made, with its distance from UTC at the end. Hours from a trip to another time zone are therefore not the ones their clock showed. reachesByHour has 24 numbers, starting at midnight.",
        "otherNotes":
            "Notes that are not reaches and are in no count of reaches; in totals, otherNotes is how many there are. \(journal): one they started themselves, on the app's page in Impulse Mirror. \(afterClosing): one about a visit to the app that had just ended; its time is when the visit ended, and its reflection is null when nothing is saved.",
        "appId":
            "A fixed short name for an app Impulse Mirror knows, otherwise the app's address, null when there is none, as for something they named themselves. Of two apps with the same name, the one added later has a number after it, such as (2).",
        "schemaVersion":
            "The version of this file's format.",
    ]
}
